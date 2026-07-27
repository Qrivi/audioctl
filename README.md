# audioctl

`audioctl` is a dependency-free Swift command-line interface for inspecting and
configuring macOS CoreAudio devices.

## Installation

Install audioctl from the Homebrew tap:

```sh
brew install qrivi/tap/audioctl
```

Prebuilt Apple Silicon and Intel archives are also available from
[GitHub Releases](https://github.com/Qrivi/audioctl/releases).

## Development

Build the Xcode project:

```sh
xcodebuild -scheme audioctl -configuration Release build
```

Run the test suite:

```sh
xcodebuild -scheme audioctl test
```


## Commands

```text
audioctl list [--type all|input|output|duplex]
audioctl show <device>

audioctl default get <input|output|system>
audioctl default set <input|output|system> <device>

audioctl volume get <device>
audioctl volume set <device> <0...1|percentage>

audioctl mute get <device>
audioctl mute set <device> <on|off|toggle>

audioctl balance get <device>
audioctl balance set <device> <0...1|left|center|right>

audioctl aggregate create <name> \
  --primary <device> \
  --member <device> [--member <device>...]
audioctl aggregate delete <device>

audioctl multi-output create <name> \
  --primary <device> \
  --member <device> [--member <device>...]
audioctl multi-output delete <device>
```

Use `--format json` (or `--json`) for machine-readable output. Use `--quiet`
to suppress successful mutation output.

## Device selectors

Commands accept any of the following:

```text
73
id:73
uid:<stable CoreAudio UID>
name:<exact name>
<exact bare name>
```

Bare numeric values are IDs. Bare non-numeric values are first compared with
UIDs and then matched against exact device names. Ambiguous names are rejected
with the matching IDs and UIDs.

## Exit statuses

```text
0   success
2   invalid command or arguments
3   device not found or ambiguous
4   unsupported operation or failed validation
5   CoreAudio/HAL failure
70  internal or JSON encoding failure
```

Errors always go to standard error. In JSON mode they use this shape:

```json
{
  "status": "error",
  "error": {
    "kind": "usage",
    "message": "Device IDs cannot be negative.",
    "exitCode": 2
  }
}
```

Aggregate creation validates names, member count, uniqueness, capabilities,
and matching sample rates. A Multi-Output Device additionally requires every
member to be output-capable.
