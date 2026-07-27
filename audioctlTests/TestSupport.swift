import XCTest

func assertCLIError(
  code: ExitCode,
  messageContaining expectedText: String,
  file: StaticString = #filePath,
  line: UInt = #line,
  _ operation: () throws -> Void
) {
  XCTAssertThrowsError(try operation(), file: file, line: line) { error in
    guard let error = error as? CLIError else {
      return XCTFail("Expected CLIError, got \(type(of: error)).", file: file, line: line)
    }

    XCTAssertEqual(error.code, code, file: file, line: line)
    XCTAssertTrue(
      error.message.contains(expectedText),
      "Expected '\(error.message)' to contain '\(expectedText)'.",
      file: file,
      line: line
    )
  }
}
