import Foundation

let rawArguments = Array(CommandLine.arguments.dropFirst())
var outputFormat = OutputFormat.text

do {
  let (options, arguments) = try GlobalOptions.extract(from: rawArguments)
  outputFormat = options.format
  let cli = AudioCLI(
    writer: OutputWriter(format: options.format, quiet: options.quiet),
    arguments: arguments
  )
  try cli.run()
  exit(ExitCode.success.rawValue)
} catch let error as CLIError {
  OutputWriter.writeError(error, format: outputFormat)
  exit(error.code.rawValue)
} catch {
  let wrapped = CLIError.internalError(error.localizedDescription)
  OutputWriter.writeError(wrapped, format: outputFormat)
  exit(wrapped.code.rawValue)
}
