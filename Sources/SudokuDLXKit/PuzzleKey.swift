import CryptoKit
import Foundation

/// A stable 128-bit digest of a puzzle's 81-digit form, used as the key for
/// per-puzzle history and the difficulty cache.
///
/// Content identity means a record survives a corpus being replaced or
/// reordered, while the key stays small: 16 bytes in memory and 22 characters
/// when stored. It is SHA-256 truncated to 16 bytes — deliberately not Swift's
/// default hashing, whose seed changes per process and cannot be persisted.
public struct PuzzleKey: Hashable, Sendable {
  public let high: UInt64
  public let low: UInt64

  public init(digits: String) {
    let digest = SHA256.hash(data: Data(digits.utf8))
    var high: UInt64 = 0
    var low: UInt64 = 0
    for (index, byte) in digest.prefix(16).enumerated() {
      if index < 8 {
        high = high << 8 | UInt64(byte)
      } else {
        low = low << 8 | UInt64(byte)
      }
    }
    self.high = high
    self.low = low
  }

  init?(bytes: [UInt8]) {
    guard bytes.count == 16 else { return nil }
    high = bytes[0..<8].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
    low = bytes[8..<16].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
  }

  /// The 16 bytes of the digest, most significant first.
  var bytes: [UInt8] {
    var bytes: [UInt8] = []
    bytes.reserveCapacity(16)
    for shift in stride(from: 56, through: 0, by: -8) {
      bytes.append(UInt8(truncatingIfNeeded: high >> UInt64(shift)))
    }
    for shift in stride(from: 56, through: 0, by: -8) {
      bytes.append(UInt8(truncatingIfNeeded: low >> UInt64(shift)))
    }
    return bytes
  }

  /// A 22-character base64url form, used as the JSON key in the history file.
  public var storageString: String {
    Data(bytes).base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  public init?(storageString: String) {
    var text =
      storageString
      .replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    while text.count % 4 != 0 { text.append("=") }
    guard let data = Data(base64Encoded: text) else { return nil }
    self.init(bytes: [UInt8](data))
  }
}
