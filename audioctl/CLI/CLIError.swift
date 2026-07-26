import CoreAudio
import Foundation

enum ExitCode: Int32 {
  case success = 0
  case usage = 2
  case notFound = 3
  case unsupported = 4
  case coreAudio = 5
  case internalError = 70
}

struct CLIError: Error {
  let code: ExitCode
  let kind: String
  let message: String

  static func usage(_ message: String) -> Self {
    Self(code: .usage, kind: "usage", message: message)
  }

  static func notFound(_ message: String) -> Self {
    Self(code: .notFound, kind: "not_found", message: message)
  }

  static func unsupported(_ message: String) -> Self {
    Self(code: .unsupported, kind: "unsupported", message: message)
  }

  static func coreAudio(operation: String, status: OSStatus) -> Self {
    let statusText = fourCharacterCode(status)
    let systemMessage = NSError(
      domain: NSOSStatusErrorDomain,
      code: Int(status),
      userInfo: nil
    ).localizedDescription

    return Self(
      code: .coreAudio,
      kind: "core_audio",
      message: "\(operation) failed with OSStatus \(status) (\(statusText)): \(systemMessage)"
    )
  }

  static func internalError(_ message: String) -> Self {
    Self(code: .internalError, kind: "internal", message: message)
  }
}

private func fourCharacterCode(_ status: OSStatus) -> String {
  let value = UInt32(bitPattern: status)
  let bytes: [UInt8] = [
    UInt8((value >> 24) & 0xff),
    UInt8((value >> 16) & 0xff),
    UInt8((value >> 8) & 0xff),
    UInt8(value & 0xff),
  ]

  guard bytes.allSatisfy({ (32...126).contains($0) }) else {
    return "non-printable"
  }

  return "'" + String(bytes: bytes, encoding: .ascii)! + "'"
}
