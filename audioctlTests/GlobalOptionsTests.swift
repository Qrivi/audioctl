import XCTest

final class GlobalOptionsTests: XCTestCase {
  func testExtractsGlobalOptionsWhereverTheyAppear() throws {
    let (options, arguments) = try GlobalOptions.extract(
      from: ["volume", "--format", "json", "get", "--quiet", "BuiltInSpeakerDevice"]
    )

    XCTAssertEqual(options.format, .json)
    XCTAssertTrue(options.quiet)
    XCTAssertEqual(arguments, ["volume", "get", "BuiltInSpeakerDevice"])
  }

  func testJsonShorthandAndFormatAssignment() throws {
    let (shorthand, shorthandArguments) = try GlobalOptions.extract(
      from: ["--json", "list"]
    )
    XCTAssertEqual(shorthand.format, .json)
    XCTAssertEqual(shorthandArguments, ["list"])

    let (assigned, assignedArguments) = try GlobalOptions.extract(
      from: ["list", "--format=text"]
    )
    XCTAssertEqual(assigned.format, .text)
    XCTAssertEqual(assignedArguments, ["list"])
  }

  func testRejectsMissingFormatValue() {
    assertCLIError(code: .usage, messageContaining: "--format requires") {
      _ = try GlobalOptions.extract(from: ["list", "--format"])
    }
  }

  func testRejectsUnknownFormat() {
    assertCLIError(code: .usage, messageContaining: "Unknown output format") {
      _ = try GlobalOptions.extract(from: ["--format", "yaml", "list"])
    }
  }
}
