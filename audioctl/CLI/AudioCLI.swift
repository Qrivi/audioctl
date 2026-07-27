import Foundation

enum ControlValueParser {
  static func volume(_ rawValue: String) throws -> Double {
    let value: Double?
    if rawValue.hasSuffix("%") {
      value = Double(rawValue.dropLast()).map { $0 / 100 }
    } else {
      value = Double(rawValue)
    }

    guard let value, value.isFinite, (0...1).contains(value) else {
      throw CLIError.usage(
        "Invalid volume '\(rawValue)'; use a scalar from 0 to 1 or a percentage such as 50%."
      )
    }
    return value
  }

  static func balance(_ rawValue: String) throws -> Double {
    let value: Double?
    switch rawValue {
    case "left":
      value = 0
    case "center", "centre":
      value = 0.5
    case "right":
      value = 1
    default:
      value = Double(rawValue)
    }

    guard let value, value.isFinite, (0...1).contains(value) else {
      throw CLIError.usage(
        "Invalid balance '\(rawValue)'; use 0 (left), 0.5 (center), 1 (right), or those names."
      )
    }
    return value
  }
}

struct GlobalOptions {
  var format: OutputFormat = .text
  var quiet = false

  static func extract(from arguments: [String]) throws -> (Self, [String]) {
    var options = Self()
    var remaining: [String] = []
    var index = 0

    while index < arguments.count {
      let argument = arguments[index]

      switch argument {
      case "--json":
        options.format = .json
      case "--quiet", "-q":
        options.quiet = true
      case "--format":
        index += 1
        guard index < arguments.count else {
          throw CLIError.usage("--format requires either 'text' or 'json'.")
        }
        options.format = try parseFormat(arguments[index])
      default:
        if argument.hasPrefix("--format=") {
          options.format = try parseFormat(String(argument.dropFirst("--format=".count)))
        } else {
          remaining.append(argument)
        }
      }

      index += 1
    }

    return (options, remaining)
  }

  private static func parseFormat(_ value: String) throws -> OutputFormat {
    guard let format = OutputFormat(rawValue: value) else {
      throw CLIError.usage("Unknown output format '\(value)'; expected 'text' or 'json'.")
    }
    return format
  }
}

private struct ArgumentCursor {
  private(set) var arguments: [String]
  private var index = 0

  init(arguments: [String]) {
    self.arguments = arguments
  }

  var isAtEnd: Bool {
    index >= arguments.count
  }

  mutating func next(_ description: String) throws -> String {
    guard !isAtEnd else {
      throw CLIError.usage("Missing \(description).")
    }
    defer { index += 1 }
    return arguments[index]
  }

  mutating func finish() throws {
    guard isAtEnd else {
      throw CLIError.usage("Unexpected argument '\(arguments[index])'.")
    }
  }
}

struct AudioCLI {
  let system = AudioSystem()
  let writer: OutputWriter
  let arguments: [String]

  func run() throws {
    guard let command = arguments.first else {
      Swift.print(Self.rootHelp)
      return
    }

    if command == "--version" || command == "version" {
      guard arguments.count == 1 else {
        throw CLIError.usage("The version command takes no arguments.")
      }
      let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
      Swift.print("audioctl \(version ?? "unknown")")
      return
    }

    if command == "help" {
      printHelp(path: Array(arguments.dropFirst()))
      return
    }

    if let helpIndex = arguments.firstIndex(of: "--help") {
      printHelp(path: Array(arguments[..<helpIndex]))
      return
    }

    let rest = Array(arguments.dropFirst())
    switch command {
    case "list":
      try runList(rest)
    case "show":
      try runShow(rest)
    case "default":
      try runDefault(rest)
    case "volume":
      try runVolume(rest)
    case "mute":
      try runMute(rest)
    case "balance":
      try runBalance(rest)
    case "aggregate":
      try runVirtual(kind: .aggregate, arguments: rest)
    case "multi-output":
      try runVirtual(kind: .multiOutput, arguments: rest)
    default:
      throw CLIError.usage("Unknown command '\(command)'. Run 'audioctl help' for usage.")
    }
  }

  private func runList(_ arguments: [String]) throws {
    var cursor = ArgumentCursor(arguments: arguments)
    var type = DeviceListType.all

    while !cursor.isAtEnd {
      let option = try cursor.next("list option")
      switch option {
      case "--type":
        let value = try cursor.next("device type")
        guard let parsed = DeviceListType(rawValue: value) else {
          throw CLIError.usage(
            "Unknown device type '\(value)'; expected all, input, output, or duplex."
          )
        }
        type = parsed
      default:
        throw CLIError.usage("Unknown list option '\(option)'.")
      }
    }

    try writer.writeList(system.snapshots(type: type))
  }

  private func runShow(_ arguments: [String]) throws {
    var cursor = ArgumentCursor(arguments: arguments)
    let selector = try cursor.next("device selector")
    try cursor.finish()
    try writer.writeDevice(system.snapshot(for: system.resolve(selector)))
  }

  private func runDefault(_ arguments: [String]) throws {
    var cursor = ArgumentCursor(arguments: arguments)
    let operation = try cursor.next("default operation ('get' or 'set')")
    let kindValue = try cursor.next("default kind ('input', 'output', or 'system')")
    guard let kind = DefaultDeviceKind(rawValue: kindValue) else {
      throw CLIError.usage(
        "Unknown default kind '\(kindValue)'; expected input, output, or system."
      )
    }

    switch operation {
    case "get":
      try cursor.finish()
      let snapshot = try system.snapshot(for: system.defaultDevice(kind))
      try writer.writeDefault(kind: kind, snapshot: snapshot)
    case "set":
      let selector = try cursor.next("device selector")
      try cursor.finish()
      let device = try system.resolve(selector)
      try system.setDefault(kind, device: device)
      let snapshot = try system.snapshot(for: device)
      try writer.writeDefaultMutation(kind: kind, snapshot: snapshot)
    default:
      throw CLIError.usage(
        "Unknown default operation '\(operation)'; expected 'get' or 'set'."
      )
    }
  }

  private func runVolume(_ arguments: [String]) throws {
    var cursor = ArgumentCursor(arguments: arguments)
    let operation = try cursor.next("volume operation ('get' or 'set')")
    let selector = try cursor.next("device selector")

    switch operation {
    case "get":
      try cursor.finish()
      let device = try system.resolve(selector)
      guard try device.isOutput() else {
        throw CLIError.unsupported("Device '\(try device.name())' is not an output device.")
      }
      guard let volume = try device.volume() else {
        throw CLIError.unsupported(
          "Device '\(try device.name())' does not expose a master output volume control."
        )
      }
      try writer.writeNumber(volume, snapshot: system.snapshot(for: device))
    case "set":
      let value = try ControlValueParser.volume(cursor.next("volume"))
      try cursor.finish()
      let device = try system.resolve(selector)
      try device.setVolume(value)
      let snapshot = try system.snapshot(for: device)
      try writer.writeNumericMutation(
        action: "volume.set",
        value: snapshot.volume ?? value,
        snapshot: snapshot,
        label: "volume"
      )
    default:
      throw CLIError.usage(
        "Unknown volume operation '\(operation)'; expected 'get' or 'set'."
      )
    }
  }

  private func runMute(_ arguments: [String]) throws {
    var cursor = ArgumentCursor(arguments: arguments)
    let operation = try cursor.next("mute operation ('get' or 'set')")
    let selector = try cursor.next("device selector")

    switch operation {
    case "get":
      try cursor.finish()
      let device = try system.resolve(selector)
      guard try device.isOutput() else {
        throw CLIError.unsupported("Device '\(try device.name())' is not an output device.")
      }
      guard let muted = try device.muted() else {
        throw CLIError.unsupported(
          "Device '\(try device.name())' does not expose a master mute control."
        )
      }
      try writer.writeBoolean(muted, snapshot: system.snapshot(for: device))
    case "set":
      let value = try cursor.next("mute value ('on', 'off', or 'toggle')")
      try cursor.finish()
      guard ["on", "true", "1", "off", "false", "0", "toggle"].contains(value) else {
        throw CLIError.usage("Mute value must be on, off, or toggle.")
      }
      let device = try system.resolve(selector)

      let muted: Bool
      switch value {
      case "on", "true", "1":
        muted = true
      case "off", "false", "0":
        muted = false
      case "toggle":
        guard let current = try device.muted() else {
          throw CLIError.unsupported(
            "Device '\(try device.name())' does not expose a master mute control."
          )
        }
        muted = !current
      default:
        preconditionFailure("Mute value was validated before device resolution.")
      }

      try device.setMuted(muted)
      let snapshot = try system.snapshot(for: device)
      try writer.writeBooleanMutation(
        action: "mute.set",
        value: snapshot.muted ?? muted,
        snapshot: snapshot,
        label: "mute"
      )
    default:
      throw CLIError.usage(
        "Unknown mute operation '\(operation)'; expected 'get' or 'set'."
      )
    }
  }

  private func runBalance(_ arguments: [String]) throws {
    var cursor = ArgumentCursor(arguments: arguments)
    let operation = try cursor.next("balance operation ('get' or 'set')")
    let selector = try cursor.next("device selector")

    switch operation {
    case "get":
      try cursor.finish()
      let device = try system.resolve(selector)
      guard try device.isOutput() else {
        throw CLIError.unsupported("Device '\(try device.name())' is not an output device.")
      }
      guard let balance = try device.balance() else {
        throw CLIError.unsupported(
          "Device '\(try device.name())' does not expose a stereo balance control."
        )
      }
      try writer.writeNumber(balance, snapshot: system.snapshot(for: device))
    case "set":
      let value = try ControlValueParser.balance(cursor.next("balance"))
      try cursor.finish()
      let device = try system.resolve(selector)
      try device.setBalance(value)
      let snapshot = try system.snapshot(for: device)
      try writer.writeNumericMutation(
        action: "balance.set",
        value: snapshot.balance ?? value,
        snapshot: snapshot,
        label: "balance"
      )
    default:
      throw CLIError.usage(
        "Unknown balance operation '\(operation)'; expected 'get' or 'set'."
      )
    }
  }

  private func runVirtual(kind: AggregateKind, arguments: [String]) throws {
    var cursor = ArgumentCursor(arguments: arguments)
    let operation = try cursor.next("\(kind.rawValue) operation ('create' or 'delete')")

    switch operation {
    case "create":
      let name = try cursor.next("virtual device name")
      var primarySelector: String?
      var memberSelectors: [String] = []

      while !cursor.isAtEnd {
        let option = try cursor.next("create option")
        switch option {
        case "--primary":
          guard primarySelector == nil else {
            throw CLIError.usage("--primary may only be specified once.")
          }
          primarySelector = try cursor.next("primary device selector")
        case "--member":
          memberSelectors.append(try cursor.next("member device selector"))
        default:
          throw CLIError.usage(
            "Unknown \(kind.rawValue) create option '\(option)'; expected --primary or --member."
          )
        }
      }

      guard let primarySelector else {
        throw CLIError.usage("\(kind.rawValue) create requires --primary <device>.")
      }
      guard !memberSelectors.isEmpty else {
        throw CLIError.usage("\(kind.rawValue) create requires at least one --member <device>.")
      }

      let primary = try system.resolve(primarySelector)
      let members = try memberSelectors.map(system.resolve)
      let created = try system.createVirtualDevice(
        kind: kind,
        name: name,
        primary: primary,
        members: members
      )
      let snapshot = try system.snapshot(for: created)
      try writer.writeMutation(
        action: "\(kind.rawValue).create",
        snapshot: snapshot,
        message: "Created \(kind.rawValue) device '\(snapshot.name)' (\(snapshot.uid))."
      )
    case "delete":
      let selector = try cursor.next("virtual device selector")
      try cursor.finish()
      let device = try system.resolve(selector)
      let snapshot = try system.snapshot(for: device)
      try system.deleteVirtualDevice(kind: kind, device: device)
      try writer.writeMutation(
        action: "\(kind.rawValue).delete",
        snapshot: snapshot,
        message: "Deleted \(kind.rawValue) device '\(snapshot.name)' (\(snapshot.uid))."
      )
    default:
      throw CLIError.usage(
        "Unknown \(kind.rawValue) operation '\(operation)'; expected 'create' or 'delete'."
      )
    }
  }

  private func printHelp(path: [String]) {
    switch path.first {
    case nil:
      Swift.print(Self.rootHelp)
    case "list":
      Swift.print(Self.listHelp)
    case "show":
      Swift.print(Self.showHelp)
    case "default":
      Swift.print(Self.defaultHelp)
    case "volume":
      Swift.print(Self.volumeHelp)
    case "mute":
      Swift.print(Self.muteHelp)
    case "balance":
      Swift.print(Self.balanceHelp)
    case "aggregate":
      Swift.print(Self.aggregateHelp)
    case "multi-output":
      Swift.print(Self.multiOutputHelp)
    default:
      Swift.print(Self.rootHelp)
    }
  }
}

extension AudioCLI {
  static let rootHelp = """
    audioctl — inspect and configure CoreAudio devices on macOS

    USAGE
      audioctl [--format text|json] [--quiet] <command>

    COMMANDS
      list                                      List audio devices
      show <device>                             Show one device
      default get <input|output|system>         Get a default device
      default set <input|output|system> <device>
                                                Set a default device
      volume get <device>                       Get master output volume
      volume set <device> <value>               Set volume (0...1 or 0%...100%)
      mute get <device>                         Get master output mute
      mute set <device> <on|off|toggle>         Change mute
      balance get <device>                      Get stereo balance
      balance set <device> <value>              Set balance (0 left, 0.5 center, 1 right)
      aggregate create|delete                   Manage channel-combining devices
      multi-output create|delete                Manage mirrored-output devices
      help [command]                            Show help
      version                                   Show version

    DEVICE SELECTORS
      73 or id:73                               Current CoreAudio numeric ID
      uid:<uid>                                 Stable exact UID
      name:<name> or an exact bare name         Human-readable name

    GLOBAL OPTIONS
      --format text|json                        Select output format
      --json                                    Alias for --format json
      --quiet, -q                               Suppress successful mutation output
      --help                                    Show command help

    Run 'audioctl help <command>' for command-specific usage.
    """

  static let listHelp = """
    USAGE
      audioctl list [--type all|input|output|duplex]

    Lists IDs, stable UIDs, names, capabilities, and current defaults.
    """

  static let showHelp = """
    USAGE
      audioctl show <device>

    Shows identity, transport, volume, mute, balance, capabilities, and default status.
    """

  static let defaultHelp = """
    USAGE
      audioctl default get <input|output|system>
      audioctl default set <input|output|system> <device>

    'system' is the output used for alerts and sound effects.
    """

  static let volumeHelp = """
    USAGE
      audioctl volume get <device>
      audioctl volume set <device> <value>

    Values may be scalars (0...1) or percentages (0%...100%).
    """

  static let muteHelp = """
    USAGE
      audioctl mute get <device>
      audioctl mute set <device> <on|off|toggle>

    Mute is available only when the device exposes a writable master mute control.
    """

  static let balanceHelp = """
    USAGE
      audioctl balance get <device>
      audioctl balance set <device> <0...1|left|center|right>

    CoreAudio represents balance as 0 for full left, 0.5 for center, and 1 for full right.
    """

  static let aggregateHelp = """
    USAGE
      audioctl aggregate create <name> --primary <device> --member <device> [--member <device>...]
      audioctl aggregate delete <device>

    An aggregate concatenates member channels into one larger virtual device.
    """

  static let multiOutputHelp = """
    USAGE
      audioctl multi-output create <name> --primary <device> --member <device> [--member <device>...]
      audioctl multi-output delete <device>

    A Multi-Output Device mirrors the same output across all members. Every member must
    be an output device. Choose the most reliable device as --primary.
    """
}
