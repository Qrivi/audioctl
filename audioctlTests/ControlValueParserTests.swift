import XCTest

final class ControlValueParserTests: XCTestCase {
  func testParsesVolumeScalarsAndPercentages() throws {
    XCTAssertEqual(try ControlValueParser.volume("0"), 0)
    XCTAssertEqual(try ControlValueParser.volume("0.5"), 0.5)
    XCTAssertEqual(try ControlValueParser.volume("1"), 1)
    XCTAssertEqual(try ControlValueParser.volume("50%"), 0.5)
    XCTAssertEqual(try ControlValueParser.volume("100%"), 1)
  }

  func testRejectsInvalidVolumeValues() {
    for value in ["", "-0.1", "1.1", "-1%", "101%", "nan", "inf", "loud"] {
      assertCLIError(code: .usage, messageContaining: "Invalid volume") {
        _ = try ControlValueParser.volume(value)
      }
    }
  }

  func testParsesBalanceNumbersAndNames() throws {
    XCTAssertEqual(try ControlValueParser.balance("left"), 0)
    XCTAssertEqual(try ControlValueParser.balance("center"), 0.5)
    XCTAssertEqual(try ControlValueParser.balance("centre"), 0.5)
    XCTAssertEqual(try ControlValueParser.balance("right"), 1)
    XCTAssertEqual(try ControlValueParser.balance("0.25"), 0.25)
  }

  func testRejectsInvalidBalanceValues() {
    for value in ["", "-0.1", "1.1", "nan", "inf", "somewhere"] {
      assertCLIError(code: .usage, messageContaining: "Invalid balance") {
        _ = try ControlValueParser.balance(value)
      }
    }
  }
}
