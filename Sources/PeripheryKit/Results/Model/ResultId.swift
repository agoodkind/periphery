import Configuration
import Foundation

/// The stable id of a result: `p2_` followed by a hash of its rule and of its identity, the USRs of its declaration.
/// A USR holds neither an absolute path nor a line number, and the USRs that periphery makes up (`SyntheticUsr`) hold
/// the path relative to the project root, so that the id survives an edit above the declaration and another checkout.
/// The USR of a `private` or `fileprivate` declaration depends on its file: moving it to another file changes its id.
///
/// The hash is the first 160 bits of the SHA-256 of the rule id and the sorted USRs, joined by NUL, written in
/// lowercase RFC 4648 base32 without padding: 32 characters, which 160 bits fill exactly, and which survive a
/// case-insensitive file system or search. The rule is part of the hash, so that two results of one declaration
/// differ. The CI fingerprints (`fingerprint(of:)`) are a separate, older contract, left as they are.
enum ResultId {
    static let prefix = "p2_"

    private static let hashByteCount = 20
    private static let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567")

    static func id(rule: RuleIdentifier, usrs: Set<String>) -> String {
        let input = ([rule.rawValue] + usrs.sorted()).joined(separator: "\0")
        return prefix + base32(Array(SHA256.digest(of: Data(input.utf8)).prefix(hashByteCount)))
    }

    /// RFC 4648 base32, lowercase and without padding.
    static func base32(_ bytes: [UInt8]) -> String {
        var encoded = ""
        var buffer: UInt32 = 0
        var bitCount = 0

        for byte in bytes {
            buffer = (buffer << 8) | UInt32(byte)
            bitCount += 8

            while bitCount >= 5 {
                bitCount -= 5
                encoded.append(alphabet[Int((buffer >> UInt32(bitCount)) & 31)])
            }
        }

        if bitCount > 0 {
            encoded.append(alphabet[Int((buffer << UInt32(5 - bitCount)) & 31)])
        }

        return encoded
    }
}

extension ScanResult {
    /// The stable id of the result, see `ResultId`.
    var id: String {
        ResultId.id(rule: rule, usrs: declaration.usrs)
    }
}
