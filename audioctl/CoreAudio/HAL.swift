import CoreAudio
import Foundation

enum HAL {
  static let systemObject = AudioObjectID(kAudioObjectSystemObject)

  static func address(
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
  ) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: scope,
      mElement: element
    )
  }

  static func has(
    objectID: AudioObjectID,
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
  ) -> Bool {
    var propertyAddress = address(
      selector: selector,
      scope: scope,
      element: element
    )
    return AudioObjectHasProperty(objectID, &propertyAddress)
  }

  static func isSettable(
    objectID: AudioObjectID,
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
  ) throws -> Bool {
    var propertyAddress = address(
      selector: selector,
      scope: scope,
      element: element
    )
    var settable = DarwinBoolean(false)
    let status = AudioObjectIsPropertySettable(objectID, &propertyAddress, &settable)
    guard status == noErr else {
      throw CLIError.coreAudio(
        operation: "Checking whether a CoreAudio property is writable", status: status)
    }
    return settable.boolValue
  }

  static func dataSize(
    objectID: AudioObjectID,
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
  ) throws -> UInt32 {
    var propertyAddress = address(
      selector: selector,
      scope: scope,
      element: element
    )
    var size: UInt32 = 0
    let status = AudioObjectGetPropertyDataSize(
      objectID,
      &propertyAddress,
      0,
      nil,
      &size
    )
    guard status == noErr else {
      throw CLIError.coreAudio(operation: "Reading a CoreAudio property size", status: status)
    }
    return size
  }

  static func read<T>(
    objectID: AudioObjectID,
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain,
    initialValue: T
  ) throws -> T {
    var propertyAddress = address(
      selector: selector,
      scope: scope,
      element: element
    )
    var value = initialValue
    var size = UInt32(MemoryLayout<T>.size)
    let status = withUnsafeMutablePointer(to: &value) { pointer in
      AudioObjectGetPropertyData(
        objectID,
        &propertyAddress,
        0,
        nil,
        &size,
        pointer
      )
    }
    guard status == noErr else {
      throw CLIError.coreAudio(operation: "Reading a CoreAudio property", status: status)
    }
    return value
  }

  static func readArray<T>(
    objectID: AudioObjectID,
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain,
    initialValue: T
  ) throws -> [T] {
    var propertyAddress = address(
      selector: selector,
      scope: scope,
      element: element
    )
    var size = try dataSize(
      objectID: objectID,
      selector: selector,
      scope: scope,
      element: element
    )

    guard size % UInt32(MemoryLayout<T>.stride) == 0 else {
      throw CLIError.internalError("CoreAudio returned an invalid array size.")
    }

    let count = Int(size) / MemoryLayout<T>.stride
    guard count > 0 else {
      return []
    }

    var values = Array(repeating: initialValue, count: count)
    let status = values.withUnsafeMutableBufferPointer { buffer in
      AudioObjectGetPropertyData(
        objectID,
        &propertyAddress,
        0,
        nil,
        &size,
        buffer.baseAddress!
      )
    }
    guard status == noErr else {
      throw CLIError.coreAudio(operation: "Reading a CoreAudio property array", status: status)
    }
    return values
  }

  static func readString(
    objectID: AudioObjectID,
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
  ) throws -> String {
    let value: CFString = try read(
      objectID: objectID,
      selector: selector,
      scope: scope,
      element: element,
      initialValue: "" as CFString
    )
    return value as String
  }

  static func readDictionary(
    objectID: AudioObjectID,
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain
  ) throws -> [String: Any] {
    let value: CFDictionary = try read(
      objectID: objectID,
      selector: selector,
      scope: scope,
      element: element,
      initialValue: [:] as CFDictionary
    )
    return value as NSDictionary as? [String: Any] ?? [:]
  }

  static func write<T>(
    objectID: AudioObjectID,
    selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
    element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain,
    value: T
  ) throws {
    var propertyAddress = address(
      selector: selector,
      scope: scope,
      element: element
    )
    var mutableValue = value
    let size = UInt32(MemoryLayout<T>.size)
    let status = withUnsafePointer(to: &mutableValue) { pointer in
      AudioObjectSetPropertyData(
        objectID,
        &propertyAddress,
        0,
        nil,
        size,
        pointer
      )
    }
    guard status == noErr else {
      throw CLIError.coreAudio(operation: "Writing a CoreAudio property", status: status)
    }
  }
}
