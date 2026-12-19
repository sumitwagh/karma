#if DEBUG
import Foundation
import os

/// DEBUG only: checks that this app opens what the web app encrypted (and logs a blob for the
/// reverse check). Run once at launch; see Console for "LockSelfTest".
enum LockSelfTest {
    static func run() {
        Task.detached(priority: .utility) {
            let log = Logger(subsystem: "com.sumitwagh.steady", category: "LockSelfTest")
            let password = "fresh start 9"
            let check = "k1.J8cnOFoN3ts+xRsJTjhPkA==.RdTRGrEUOZpKFCBm.RSmzK4draFUTpWHWF1rCGOnZ+rqy08nSyv9Hzxk="
            let blob = "k1.J8cnOFoN3ts+xRsJTjhPkA==.sEOrGL9A/UhuzVYf.c3VJwM+dy9uOihpdbnrBnLT6nW4BNkIBpxNWH/x6sQ9tkEuyNZR+JX/FN8ofQw/9EC8qFsc+81ly7GfHsohSEcmIQABr6Rk7tqqVfe4/qkSpwhg+7TqBytZgRg6//Przj138MNuSP32ZimcR8nDTyLFVfcUmrfPR4drAh0fSWERHwOesn7aU7A3miQNqh8c81Y3QlNpAQB17Gdsx/NTKKAknsDG2rwKBS7djaqj8N4W8aQuCW+IVILvNBhPy8Y3fXDA79In1KxJuJp/lqw2XpPuCp0i50DKjqM+ALKgdDMfhukLOtKPnRecraRJdYMgVwb9TBE6NdsSncXLlgNZargWQqw/c+gDic0INyG19"
            guard let salt = LockCrypto.salt(of: check), let key = LockCrypto.deriveKey(password: password, salt: salt) else {
                log.error("LockSelfTest FAIL: key"); return
            }
            let okCheck = LockCrypto.verify(check: check, key: key)
            let opened = LockCrypto.open(blob, key: key).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let okBlob = opened.contains("Surprise party for Asha")
            let wrong = LockCrypto.deriveKey(password: "nope", salt: salt).map { LockCrypto.verify(check: check, key: $0) } ?? true
            let mine = LockCrypto.seal(Data("{\"title\":\"Made on Apple\",\"notes\":\"native→web\"}".utf8), key: key, salt: salt) ?? ""
            log.notice("LockSelfTest \(okCheck && okBlob && !wrong ? "PASS" : "FAIL", privacy: .public) check=\(okCheck, privacy: .public) blob=\(okBlob, privacy: .public) wrongRejected=\(!wrong, privacy: .public)")
            log.notice("LockSelfTest nativeBlob=\(mine, privacy: .public)")
        }
    }
}
#endif
