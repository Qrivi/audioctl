import CoreAudio
import Foundation

enum DeviceTransport: String, Codable {
  case avb
  case aggregate
  case airplay
  case autoAggregate = "auto-aggregate"
  case bluetooth
  case bluetoothLE = "bluetooth-le"
  case builtIn = "built-in"
  case displayPort = "display-port"
  case fireWire = "firewire"
  case hdmi
  case pci
  case thunderbolt
  case usb
  case virtual
  case unknown

  init(coreAudioValue: UInt32) {
    switch coreAudioValue {
    case kAudioDeviceTransportTypeAVB:
      self = .avb
    case kAudioDeviceTransportTypeAggregate:
      self = .aggregate
    case kAudioDeviceTransportTypeAirPlay:
      self = .airplay
    case kAudioDeviceTransportTypeAutoAggregate:
      self = .autoAggregate
    case kAudioDeviceTransportTypeBluetooth:
      self = .bluetooth
    case kAudioDeviceTransportTypeBluetoothLE:
      self = .bluetoothLE
    case kAudioDeviceTransportTypeBuiltIn:
      self = .builtIn
    case kAudioDeviceTransportTypeDisplayPort:
      self = .displayPort
    case kAudioDeviceTransportTypeFireWire:
      self = .fireWire
    case kAudioDeviceTransportTypeHDMI:
      self = .hdmi
    case kAudioDeviceTransportTypePCI:
      self = .pci
    case kAudioDeviceTransportTypeThunderbolt:
      self = .thunderbolt
    case kAudioDeviceTransportTypeUSB:
      self = .usb
    case kAudioDeviceTransportTypeVirtual:
      self = .virtual
    default:
      self = .unknown
    }
  }
}

enum VirtualDeviceKind: String, Codable {
  case aggregate
  case multiOutput = "multi-output"
}

struct DeviceCapabilities: Codable {
  let volume: Bool
  let mute: Bool
  let balance: Bool
}

struct DeviceDefaults: Codable {
  let input: Bool
  let output: Bool
  let system: Bool
}

struct AudioDeviceSnapshot: Codable {
  let id: AudioDeviceID
  let uid: String
  let name: String
  let isInput: Bool
  let isOutput: Bool
  let transport: DeviceTransport
  let virtualKind: VirtualDeviceKind?
  let sampleRate: Double?
  let volume: Double?
  let muted: Bool?
  let balance: Double?
  let capabilities: DeviceCapabilities
  let defaults: DeviceDefaults
}

struct DeviceReference: Codable {
  let id: AudioDeviceID
  let uid: String
  let name: String

  init(snapshot: AudioDeviceSnapshot) {
    id = snapshot.id
    uid = snapshot.uid
    name = snapshot.name
  }
}

struct AudioDevice {
  let id: AudioDeviceID

  func name() throws -> String {
    try HAL.readString(
      objectID: id,
      selector: kAudioObjectPropertyName
    )
  }

  func uid() throws -> String {
    try HAL.readString(
      objectID: id,
      selector: kAudioDevicePropertyDeviceUID
    )
  }

  func streams(scope: AudioObjectPropertyScope) throws -> [AudioStreamID] {
    guard
      HAL.has(
        objectID: id,
        selector: kAudioDevicePropertyStreams,
        scope: scope
      )
    else {
      return []
    }

    return try HAL.readArray(
      objectID: id,
      selector: kAudioDevicePropertyStreams,
      scope: scope,
      initialValue: AudioStreamID(0)
    )
  }

  func isInput() throws -> Bool {
    try !streams(scope: kAudioDevicePropertyScopeInput).isEmpty
  }

  func isOutput() throws -> Bool {
    try !streams(scope: kAudioDevicePropertyScopeOutput).isEmpty
  }

  func transport() throws -> DeviceTransport {
    guard
      HAL.has(
        objectID: id,
        selector: kAudioDevicePropertyTransportType
      )
    else {
      return .unknown
    }

    let value: UInt32 = try HAL.read(
      objectID: id,
      selector: kAudioDevicePropertyTransportType,
      initialValue: 0
    )
    return DeviceTransport(coreAudioValue: value)
  }

  func virtualKind() throws -> VirtualDeviceKind? {
    guard try transport() == .aggregate,
      HAL.has(
        objectID: id,
        selector: kAudioAggregateDevicePropertyComposition
      )
    else {
      return nil
    }

    let composition = try HAL.readDictionary(
      objectID: id,
      selector: kAudioAggregateDevicePropertyComposition
    )
    let stacked = (composition[kAudioAggregateDeviceIsStackedKey] as? NSNumber)?.boolValue ?? false
    return stacked ? .multiOutput : .aggregate
  }

  func sampleRate() throws -> Double? {
    guard
      HAL.has(
        objectID: id,
        selector: kAudioDevicePropertyNominalSampleRate
      )
    else {
      return nil
    }

    return try HAL.read(
      objectID: id,
      selector: kAudioDevicePropertyNominalSampleRate,
      initialValue: Float64(0)
    )
  }

  func supportsVolume() -> Bool {
    HAL.has(
      objectID: id,
      selector: kAudioDevicePropertyVolumeScalar,
      scope: kAudioDevicePropertyScopeOutput
    )
  }

  func supportsMute() -> Bool {
    HAL.has(
      objectID: id,
      selector: kAudioDevicePropertyMute,
      scope: kAudioDevicePropertyScopeOutput
    )
  }

  func supportsBalance() -> Bool {
    HAL.has(
      objectID: id,
      selector: kAudioDevicePropertyStereoPan,
      scope: kAudioDevicePropertyScopeOutput
    )
  }

  func volume() throws -> Double? {
    guard supportsVolume() else {
      return nil
    }

    let value: Float32 = try HAL.read(
      objectID: id,
      selector: kAudioDevicePropertyVolumeScalar,
      scope: kAudioDevicePropertyScopeOutput,
      initialValue: 0
    )
    return Double(value)
  }

  func muted() throws -> Bool? {
    guard supportsMute() else {
      return nil
    }

    let value: UInt32 = try HAL.read(
      objectID: id,
      selector: kAudioDevicePropertyMute,
      scope: kAudioDevicePropertyScopeOutput,
      initialValue: 0
    )
    return value != 0
  }

  func balance() throws -> Double? {
    guard supportsBalance() else {
      return nil
    }

    let value: Float32 = try HAL.read(
      objectID: id,
      selector: kAudioDevicePropertyStereoPan,
      scope: kAudioDevicePropertyScopeOutput,
      initialValue: 0.5
    )
    return Double(value)
  }

  func setVolume(_ value: Double) throws {
    guard try isOutput() else {
      throw CLIError.unsupported("Device '\(try name())' is not an output device.")
    }
    guard value.isFinite, (0...1).contains(value) else {
      throw CLIError.usage(
        "Volume must be between 0 and 1, or expressed as a percentage such as 50%.")
    }
    guard supportsVolume() else {
      throw CLIError.unsupported(
        "Device '\(try name())' does not expose a master output volume control.")
    }
    guard
      try HAL.isSettable(
        objectID: id,
        selector: kAudioDevicePropertyVolumeScalar,
        scope: kAudioDevicePropertyScopeOutput
      )
    else {
      throw CLIError.unsupported("The volume of device '\(try name())' is read-only.")
    }

    try HAL.write(
      objectID: id,
      selector: kAudioDevicePropertyVolumeScalar,
      scope: kAudioDevicePropertyScopeOutput,
      value: Float32(value)
    )
  }

  func setMuted(_ value: Bool) throws {
    guard try isOutput() else {
      throw CLIError.unsupported("Device '\(try name())' is not an output device.")
    }
    guard supportsMute() else {
      throw CLIError.unsupported("Device '\(try name())' does not expose a master mute control.")
    }
    guard
      try HAL.isSettable(
        objectID: id,
        selector: kAudioDevicePropertyMute,
        scope: kAudioDevicePropertyScopeOutput
      )
    else {
      throw CLIError.unsupported("The mute state of device '\(try name())' is read-only.")
    }

    try HAL.write(
      objectID: id,
      selector: kAudioDevicePropertyMute,
      scope: kAudioDevicePropertyScopeOutput,
      value: UInt32(value ? 1 : 0)
    )
  }

  func setBalance(_ value: Double) throws {
    guard try isOutput() else {
      throw CLIError.unsupported("Device '\(try name())' is not an output device.")
    }
    guard value.isFinite, (0...1).contains(value) else {
      throw CLIError.usage("Balance must be between 0 (left) and 1 (right); 0.5 is centered.")
    }
    guard supportsBalance() else {
      throw CLIError.unsupported("Device '\(try name())' does not expose a stereo balance control.")
    }
    guard
      try HAL.isSettable(
        objectID: id,
        selector: kAudioDevicePropertyStereoPan,
        scope: kAudioDevicePropertyScopeOutput
      )
    else {
      throw CLIError.unsupported("The balance of device '\(try name())' is read-only.")
    }

    try HAL.write(
      objectID: id,
      selector: kAudioDevicePropertyStereoPan,
      scope: kAudioDevicePropertyScopeOutput,
      value: Float32(value)
    )
  }

  func snapshot(defaultIDs: DefaultDeviceIDs) throws -> AudioDeviceSnapshot {
    let input = try isInput()
    let output = try isOutput()
    let transport = try transport()
    let volume = try self.volume()
    let muted = try self.muted()
    let balance = try self.balance()

    return AudioDeviceSnapshot(
      id: id,
      uid: try uid(),
      name: try name(),
      isInput: input,
      isOutput: output,
      transport: transport,
      virtualKind: try virtualKind(),
      sampleRate: try sampleRate(),
      volume: volume,
      muted: muted,
      balance: balance,
      capabilities: DeviceCapabilities(
        volume: supportsVolume(),
        mute: supportsMute(),
        balance: supportsBalance()
      ),
      defaults: DeviceDefaults(
        input: defaultIDs.input == id,
        output: defaultIDs.output == id,
        system: defaultIDs.system == id
      )
    )
  }
}
