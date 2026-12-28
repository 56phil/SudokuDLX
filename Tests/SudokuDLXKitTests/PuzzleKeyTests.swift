import SudokuDLXKit
import XCTest

final class PuzzleKeyTests: XCTestCase {
  private let platinum =
    "000000012000000003002300400001800005060070800000009000008500000900040500470006000"

  /// Pins the algorithm: a key must be the same in the next process on the next
  /// release, or every stored record would detach from its puzzle.
  func testDigestIsStable() {
    let key = PuzzleKey(digits: platinum)
    XCTAssertEqual(key.high, 0x5025_318c_203b_cbcf)
    XCTAssertEqual(key.low, 0x752e_1a61_2d2a_ea07)
  }

  func testStorageStringRoundTrips() throws {
    let key = PuzzleKey(digits: platinum)
    XCTAssertEqual(key.storageString.count, 22)
    XCTAssertEqual(try XCTUnwrap(PuzzleKey(storageString: key.storageString)), key)
    XCTAssertNil(PuzzleKey(storageString: "not base64"))
    XCTAssertNil(PuzzleKey(storageString: ""))
  }

  func testDifferentPuzzlesGetDifferentKeys() {
    var other = Array(platinum)
    other[0] = "1"
    XCTAssertNotEqual(PuzzleKey(digits: platinum), PuzzleKey(digits: String(other)))
  }
}
