import Foundation
import CryptoKit
import CommonCrypto

/// Encryption for locked lists and tasks, byte-for-byte compatible with the web app
/// (web/src/lib/lockbox.ts), so one password opens the same items everywhere.
///
/// • Key: PBKDF2-HMAC-SHA256(password in NFC, 16-byte random salt, 600,000 rounds) → 256 bits.
/// • Cipher: AES-256-GCM with a random 12-byte nonce.
/// • Blob: "k1.<salt>.<nonce>.<ciphertext+tag>" (standard base64).
enum LockCrypto {
    static let iterations: UInt32 = 600_000
    static let checkPlaintext = "karma-lock-v1"

    struct Parts { let salt: String; let nonce: Data; let ciphertext: Data }

    static func parse(_ blob: String) -> Parts? {
        let p = blob.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard p.count == 4, p[0] == "k1", let n = Data(base64Encoded: p[2]), let c = Data(base64Encoded: p[3]), n.count == 12, c.count >= 16 else { return nil }
        return Parts(salt: p[1], nonce: n, ciphertext: c)
    }

    static func salt(of blob: String?) -> String? { blob.flatMap(parse)?.salt }

    static func newSalt() -> String {
        var b = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, b.count, &b)
        return Data(b).base64EncodedString()
    }

    /// Slow on purpose (~0.3 s); call off the main thread.
    static func deriveKey(password: String, salt: String) -> SymmetricKey? {
        guard let saltData = Data(base64Encoded: salt) else { return nil }
        let pw = Array(password.precomposedStringWithCanonicalMapping.utf8)
        var out = [UInt8](repeating: 0, count: 32)
        let status = saltData.withUnsafeBytes { s -> Int32 in
            pw.withUnsafeBufferPointer { p in
                p.baseAddress!.withMemoryRebound(to: Int8.self, capacity: pw.count) { pp in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pp, pw.count,
                                         s.bindMemory(to: UInt8.self).baseAddress, saltData.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations, &out, out.count)
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return SymmetricKey(data: out)
    }

    static func seal(_ plaintext: Data, key: SymmetricKey, salt: String) -> String? {
        guard let box = try? AES.GCM.seal(plaintext, using: key) else { return nil }
        let nonce = box.nonce.withUnsafeBytes { Data($0) }
        return "k1.\(salt).\(nonce.base64EncodedString()).\((box.ciphertext + box.tag).base64EncodedString())"
    }

    static func open(_ blob: String, key: SymmetricKey) -> Data? {
        guard let p = parse(blob), let nonce = try? AES.GCM.Nonce(data: p.nonce),
              let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: p.ciphertext.dropLast(16), tag: p.ciphertext.suffix(16))
        else { return nil }
        return try? AES.GCM.open(box, using: key)
    }

    static func makeCheck(key: SymmetricKey, salt: String) -> String? { seal(Data(checkPlaintext.utf8), key: key, salt: salt) }

    static func verify(check: String, key: SymmetricKey) -> Bool {
        open(check, key: key).flatMap { String(data: $0, encoding: .utf8) } == checkPlaintext
    }
}
