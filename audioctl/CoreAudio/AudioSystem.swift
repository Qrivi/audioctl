import CoreAudio
import Foundation

enum DefaultDeviceKind: String, Codable {
  case input
  case output
  case system

  var selector: AudioObjectPropertySelector {
    switch self {
    case .input:
      kAudioHardwarePropertyDefaultInputDevice
    case .output:
      kAudioHardwarePropertyDefaultOutputDevice
    case .system:
      kAudioHardwarePropertyDefaultSystemOutputDevice
    }
  }

  var requiredCapability: String {
    self == .input ? "input" : "output"
  }
}

struct DefaultDeviceIDs {
  let input: AudioDeviceID?
  let output: AudioDeviceID?
  let system: AudioDeviceID?
}

enum DeviceListType: String {
  case all
  case input
  case output
  case duplex

  func includes(_ snapshot: AudioDeviceSnapshot) -> Bool {
    switch self {
    case .all:
      true
    case .input:
      snapshot.isInput
    case .output:
      snapshot.isOutput
    case .duplex:
      snapshot.isInput && snapshot.isOutput
    }
  }
}

enum AggregateKind: String, Codable {
  case aggregate
  case multiOutput = "multi-output"

  var virtualKind: VirtualDeviceKind {
    switch self {
    case .aggregate:
      .aggregate
    case .multiOutput:
      .multiOutput
    }
  }
}

struct AudioSystem {
  func devices() throws -> [AudioDevice] {
    guard
      HAL.has(
        objectID: HAL.systemObject,
        selector: kAudioHardwarePropertyDevices
      )
    else {
      throw CLIError.coreAudio(
        operation: "Enumerating audio devices",
        status: kAudioHardwareUnknownPropertyError
      )
    }

    let ids: [AudioDeviceID] = try HAL.readArray(
      objectID: HAL.systemObject,
      selector: kAudioHardwarePropertyDevices,
      initialValue: AudioDeviceID(0)
    )

    // An empty result is legitimate on some headless systems. The important
    // distinction is that CoreAudio read failures are thrown, never replaced
    // with an empty list.
    return ids.map(AudioDevice.init(id:))
  }

  func defaultIDs() throws -> DefaultDeviceIDs {
    DefaultDeviceIDs(
      input: try readDefaultID(.input),
      output: try readDefaultID(.output),
      system: try readDefaultID(.system)
    )
  }

  func snapshots(type: DeviceListType = .all) throws -> [AudioDeviceSnapshot] {
    let defaults = try defaultIDs()
    return try devices()
      .map { try $0.snapshot(defaultIDs: defaults) }
      .filter(type.includes)
      .sorted {
        if $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedSame {
          return $0.uid < $1.uid
        }
        return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
      }
  }

  func snapshot(for device: AudioDevice) throws -> AudioDeviceSnapshot {
    try device.snapshot(defaultIDs: defaultIDs())
  }

  func resolve(_ selector: String) throws -> AudioDevice {
    guard !selector.isEmpty else {
      throw CLIError.usage("A device selector cannot be empty.")
    }

    let available = try devices()
    let identities = try available.map { device in
      (device: device, name: try device.name(), uid: try device.uid())
    }

    if selector.hasPrefix("id:") {
      return try resolveID(String(selector.dropFirst(3)), in: identities)
    }

    if selector.hasPrefix("uid:") {
      let uid = String(selector.dropFirst(4))
      guard !uid.isEmpty else {
        throw CLIError.usage("A uid: selector must include a UID.")
      }
      guard let match = identities.first(where: { $0.uid == uid }) else {
        throw CLIError.notFound("No audio device has UID '\(uid)'.")
      }
      return match.device
    }

    if selector.hasPrefix("name:") {
      let name = String(selector.dropFirst(5))
      guard !name.isEmpty else {
        throw CLIError.usage("A name: selector must include a device name.")
      }
      return try resolveName(name, in: identities)
    }

    if selector.allSatisfy(\.isNumber) {
      return try resolveID(selector, in: identities)
    }

    if selector.first == "-", selector.dropFirst().allSatisfy(\.isNumber) {
      throw CLIError.usage("Device IDs cannot be negative.")
    }

    if let uidMatch = identities.first(where: { $0.uid == selector }) {
      return uidMatch.device
    }

    return try resolveName(selector, in: identities)
  }

  func defaultDevice(_ kind: DefaultDeviceKind) throws -> AudioDevice {
    guard let id = try readDefaultID(kind) else {
      throw CLIError.notFound("macOS has no default \(kind.rawValue) audio device.")
    }
    return AudioDevice(id: id)
  }

  func setDefault(_ kind: DefaultDeviceKind, device: AudioDevice) throws {
    let supportsRequiredCapability: Bool
    switch kind {
    case .input:
      supportsRequiredCapability = try device.isInput()
    case .output, .system:
      supportsRequiredCapability = try device.isOutput()
    }

    guard supportsRequiredCapability else {
      throw CLIError.unsupported(
        "Device '\(try device.name())' is not an \(kind.requiredCapability) device."
      )
    }

    guard
      try HAL.isSettable(
        objectID: HAL.systemObject,
        selector: kind.selector
      )
    else {
      throw CLIError.unsupported("The default \(kind.rawValue) device is read-only.")
    }

    try HAL.write(
      objectID: HAL.systemObject,
      selector: kind.selector,
      value: device.id
    )
  }

  func createVirtualDevice(
    kind: AggregateKind,
    name: String,
    primary: AudioDevice,
    members: [AudioDevice]
  ) throws -> AudioDevice {
    let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedName.isEmpty else {
      throw CLIError.usage("The virtual device name cannot be empty.")
    }
    guard !members.isEmpty else {
      throw CLIError.usage("At least one --member device is required.")
    }

    let allDevices = [primary] + members
    let uids = try allDevices.map { try $0.uid() }
    guard Set(uids).count == uids.count else {
      throw CLIError.usage("The primary device and members must be unique.")
    }

    if kind == .multiOutput {
      for device in allDevices where try !device.isOutput() {
        throw CLIError.unsupported(
          "Multi-Output member '\(try device.name())' is not an output device."
        )
      }
    } else {
      for device in allDevices where try !device.isInput() && !device.isOutput() {
        throw CLIError.unsupported(
          "Aggregate member '\(try device.name())' has no audio input or output streams."
        )
      }
    }

    let rates = try allDevices.compactMap { device -> Double? in
      try device.sampleRate()
    }
    if let expectedRate = rates.first,
      rates.dropFirst().contains(where: { abs($0 - expectedRate) > 0.5 })
    {
      let details = try allDevices.compactMap { device -> String? in
        guard let rate = try device.sampleRate() else {
          return nil
        }
        return "\(try device.name())=\(String(format: "%.0f", rate))Hz"
      }.joined(separator: ", ")
      throw CLIError.unsupported(
        "Virtual-device members must use the same sample rate (\(details)). Align them in Audio MIDI Setup first."
      )
    }

    let existingNames = try devices().map { try $0.name() }
    guard
      !existingNames.contains(where: {
        $0.compare(trimmedName, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
      })
    else {
      throw CLIError.usage("An audio device named '\(trimmedName)' already exists.")
    }

    let primaryUID = try primary.uid()
    let subdevices: [[String: Any]] = try allDevices.map { device in
      [
        kAudioSubDeviceUIDKey: try device.uid(),
        kAudioSubDeviceDriftCompensationKey: device.id == primary.id ? 0 : 1,
      ]
    }

    let description: [String: Any] = [
      kAudioAggregateDeviceNameKey: trimmedName,
      kAudioAggregateDeviceUIDKey: "com.audioctl.\(UUID().uuidString)",
      kAudioAggregateDeviceSubDeviceListKey: subdevices,
      kAudioAggregateDeviceMainSubDeviceKey: primaryUID,
      kAudioAggregateDeviceIsStackedKey: kind == .multiOutput ? 1 : 0,
    ]

    var newDeviceID = AudioDeviceID(0)
    let status = AudioHardwareCreateAggregateDevice(
      description as CFDictionary,
      &newDeviceID
    )
    guard status == noErr else {
      throw CLIError.coreAudio(
        operation: "Creating \(kind.rawValue) device '\(trimmedName)'",
        status: status
      )
    }

    guard newDeviceID != kAudioObjectUnknown else {
      throw CLIError.internalError("CoreAudio created a virtual device without returning its ID.")
    }

    return AudioDevice(id: newDeviceID)
  }

  func deleteVirtualDevice(kind: AggregateKind, device: AudioDevice) throws {
    guard try device.transport() == .aggregate else {
      throw CLIError.unsupported(
        "Device '\(try device.name())' is not a user-created aggregate device.")
    }

    if let actualKind = try device.virtualKind(), actualKind != kind.virtualKind {
      throw CLIError.unsupported(
        "Device '\(try device.name())' is a \(actualKind.rawValue), not a \(kind.rawValue) device."
      )
    }

    let status = AudioHardwareDestroyAggregateDevice(device.id)
    guard status == noErr else {
      throw CLIError.coreAudio(
        operation: "Deleting \(kind.rawValue) device '\(try device.name())'",
        status: status
      )
    }
  }

  private func readDefaultID(_ kind: DefaultDeviceKind) throws -> AudioDeviceID? {
    guard
      HAL.has(
        objectID: HAL.systemObject,
        selector: kind.selector
      )
    else {
      return nil
    }

    let id: AudioDeviceID = try HAL.read(
      objectID: HAL.systemObject,
      selector: kind.selector,
      initialValue: kAudioObjectUnknown
    )
    return id == kAudioObjectUnknown ? nil : id
  }

  private func resolveID(
    _ value: String,
    in identities: [(device: AudioDevice, name: String, uid: String)]
  ) throws -> AudioDevice {
    guard !value.isEmpty, value.allSatisfy(\.isNumber) else {
      throw CLIError.usage("'\(value)' is not a valid non-negative audio device ID.")
    }
    guard let id = AudioDeviceID(value) else {
      throw CLIError.usage("Audio device ID '\(value)' is outside the UInt32 range.")
    }
    guard let match = identities.first(where: { $0.device.id == id }) else {
      throw CLIError.notFound("No audio device has ID \(id).")
    }
    return match.device
  }

  private func resolveName(
    _ name: String,
    in identities: [(device: AudioDevice, name: String, uid: String)]
  ) throws -> AudioDevice {
    let exact = identities.filter { $0.name == name }
    if exact.count == 1 {
      return exact[0].device
    }
    if exact.count > 1 {
      throw ambiguousName(name, matches: exact)
    }

    let insensitive = identities.filter {
      $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }
    if insensitive.count == 1 {
      return insensitive[0].device
    }
    if insensitive.count > 1 {
      throw ambiguousName(name, matches: insensitive)
    }

    throw CLIError.notFound(
      "No audio device matches '\(name)'. Use 'audioctl list' to see IDs, UIDs, and exact names."
    )
  }

  private func ambiguousName(
    _ name: String,
    matches: [(device: AudioDevice, name: String, uid: String)]
  ) -> CLIError {
    let choices =
      matches
      .map { "id:\($0.device.id) / uid:\($0.uid)" }
      .joined(separator: ", ")
    return CLIError.notFound(
      "Device name '\(name)' is ambiguous. Select one explicitly with \(choices)."
    )
  }
}
