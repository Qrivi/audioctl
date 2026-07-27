import Foundation

enum OutputFormat: String {
  case text
  case json
}

struct ErrorResponse: Encodable {
  let status = "error"
  let error: ErrorBody

  struct ErrorBody: Encodable {
    let kind: String
    let message: String
    let exitCode: Int32
  }
}

struct DeviceMutationResponse: Encodable {
  let status = "ok"
  let action: String
  let device: DeviceReference
}

struct DefaultMutationResponse: Encodable {
  let status = "ok"
  let action: String
  let kind: DefaultDeviceKind
  let device: DeviceReference
}

struct NumericMutationResponse: Encodable {
  let status = "ok"
  let action: String
  let device: DeviceReference
  let value: Double
}

struct BooleanMutationResponse: Encodable {
  let status = "ok"
  let action: String
  let device: DeviceReference
  let value: Bool
}

struct NumericControlResponse: Codable {
  let device: DeviceReference
  let value: Double
}

struct BooleanControlResponse: Codable {
  let device: DeviceReference
  let value: Bool
}

struct DefaultDeviceResponse: Codable {
  let kind: DefaultDeviceKind
  let device: AudioDeviceSnapshot
}

struct OutputWriter {
  let format: OutputFormat
  let quiet: Bool

  func encode<T: Encodable>(_ value: T) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]

    do {
      let data = try encoder.encode(value)
      guard let string = String(data: data, encoding: .utf8) else {
        throw CLIError.internalError("JSON output was not valid UTF-8.")
      }
      return string
    } catch let error as CLIError {
      throw error
    } catch {
      throw CLIError.internalError("Encoding JSON output failed: \(error.localizedDescription)")
    }
  }

  func writeJSON<T: Encodable>(_ value: T) throws {
    Swift.print(try encode(value))
  }

  func writeList(_ snapshots: [AudioDeviceSnapshot]) throws {
    if format == .json {
      try writeJSON(snapshots)
      return
    }

    let rows = snapshots.map { snapshot in
      let type: String
      switch (snapshot.isInput, snapshot.isOutput) {
      case (true, true):
        type = "duplex"
      case (true, false):
        type = "input"
      case (false, true):
        type = "output"
      case (false, false):
        type = "none"
      }

      let defaults = [
        snapshot.defaults.input ? "input" : nil,
        snapshot.defaults.output ? "output" : nil,
        snapshot.defaults.system ? "system" : nil,
      ].compactMap { $0 }.joined(separator: ",")

      return [
        String(snapshot.id),
        type,
        defaults.isEmpty ? "-" : defaults,
        snapshot.name,
        snapshot.uid,
      ]
    }

    let headers = ["ID", "TYPE", "DEFAULT", "NAME", "UID"]
    let widths = headers.indices.map { column in
      ([headers[column]] + rows.map { $0[column] })
        .map(\.count)
        .max()!
    }

    func render(_ columns: [String]) -> String {
      columns.indices.map { column in
        guard column < columns.count - 1 else {
          return columns[column]
        }
        let padding = String(repeating: " ", count: widths[column] - columns[column].count)
        return columns[column] + padding
      }.joined(separator: "  ")
    }

    Swift.print(render(headers))
    for row in rows {
      Swift.print(render(row))
    }
  }

  func writeDevice(_ snapshot: AudioDeviceSnapshot) throws {
    if format == .json {
      try writeJSON(snapshot)
      return
    }

    let fields = [
      ("id", String(snapshot.id)),
      ("uid", snapshot.uid),
      ("name", snapshot.name),
      ("input", String(snapshot.isInput)),
      ("output", String(snapshot.isOutput)),
      ("transport", snapshot.transport.rawValue),
      ("virtual-kind", snapshot.virtualKind?.rawValue ?? "-"),
      ("sample-rate", snapshot.sampleRate.map(formatNumber) ?? "-"),
      ("volume", snapshot.volume.map(formatNumber) ?? "-"),
      ("muted", snapshot.muted.map(String.init) ?? "-"),
      ("balance", snapshot.balance.map(formatNumber) ?? "-"),
      ("supports-volume", String(snapshot.capabilities.volume)),
      ("supports-mute", String(snapshot.capabilities.mute)),
      ("supports-balance", String(snapshot.capabilities.balance)),
      ("default-input", String(snapshot.defaults.input)),
      ("default-output", String(snapshot.defaults.output)),
      ("default-system", String(snapshot.defaults.system)),
    ]
    let labelWidth = fields.map(\.0.count).max()!

    for (label, value) in fields {
      let padding = String(repeating: " ", count: labelWidth - label.count)
      Swift.print("\(label)\(padding)  \(value)")
    }
  }

  func writeDefault(kind: DefaultDeviceKind, snapshot: AudioDeviceSnapshot) throws {
    if format == .json {
      try writeJSON(DefaultDeviceResponse(kind: kind, device: snapshot))
    } else {
      Swift.print("\(snapshot.name)\t\(snapshot.id)\t\(snapshot.uid)")
    }
  }

  func writeNumber(_ value: Double, snapshot: AudioDeviceSnapshot) throws {
    if format == .json {
      try writeJSON(
        NumericControlResponse(
          device: DeviceReference(snapshot: snapshot),
          value: value
        )
      )
    } else {
      Swift.print(formatNumber(value))
    }
  }

  func writeBoolean(_ value: Bool, snapshot: AudioDeviceSnapshot) throws {
    if format == .json {
      try writeJSON(
        BooleanControlResponse(
          device: DeviceReference(snapshot: snapshot),
          value: value
        )
      )
    } else {
      Swift.print(value ? "on" : "off")
    }
  }

  func writeMutation(action: String, snapshot: AudioDeviceSnapshot, message: String) throws {
    guard !quiet else {
      return
    }

    if format == .json {
      try writeJSON(
        DeviceMutationResponse(
          action: action,
          device: DeviceReference(snapshot: snapshot)
        )
      )
    } else {
      Swift.print(message)
    }
  }

  func writeDefaultMutation(kind: DefaultDeviceKind, snapshot: AudioDeviceSnapshot) throws {
    guard !quiet else {
      return
    }

    if format == .json {
      try writeJSON(
        DefaultMutationResponse(
          action: "default.set",
          kind: kind,
          device: DeviceReference(snapshot: snapshot)
        )
      )
    } else {
      Swift.print(
        "Set default \(kind.rawValue) device to '\(snapshot.name)' (\(snapshot.uid))."
      )
    }
  }

  func writeNumericMutation(
    action: String,
    value: Double,
    snapshot: AudioDeviceSnapshot,
    label: String
  ) throws {
    guard !quiet else {
      return
    }

    if format == .json {
      try writeJSON(
        NumericMutationResponse(
          action: action,
          device: DeviceReference(snapshot: snapshot),
          value: value
        )
      )
    } else {
      Swift.print("Set \(label) of '\(snapshot.name)' to \(formatNumber(value)).")
    }
  }

  func writeBooleanMutation(
    action: String,
    value: Bool,
    snapshot: AudioDeviceSnapshot,
    label: String
  ) throws {
    guard !quiet else {
      return
    }

    if format == .json {
      try writeJSON(
        BooleanMutationResponse(
          action: action,
          device: DeviceReference(snapshot: snapshot),
          value: value
        )
      )
    } else {
      Swift.print("Set \(label) of '\(snapshot.name)' to \(value ? "on" : "off").")
    }
  }

  static func writeError(_ error: CLIError, format: OutputFormat) {
    let text: String

    if format == .json {
      let response = ErrorResponse(
        error: .init(
          kind: error.kind,
          message: error.message,
          exitCode: error.code.rawValue
        )
      )
      let encoder = JSONEncoder()
      encoder.outputFormatting = [.sortedKeys]
      if let data = try? encoder.encode(response),
        let encoded = String(data: data, encoding: .utf8)
      {
        text = encoded + "\n"
      } else {
        text = "error: \(error.message)\n"
      }
    } else {
      text = "error: \(error.message)\n"
    }

    FileHandle.standardError.write(Data(text.utf8))
  }

  private func formatNumber(_ value: Double) -> String {
    String(format: "%.6g", value)
  }
}
