import Foundation
import LiftCore
import Security

/// The receiver on the Mac. Its address and key arrive when tools/install.sh launches the app, then stay in the keychain.
struct Mac: Codable {
    let url: URL, key: String

    struct Problem: LocalizedError { let errorDescription: String? }
    struct Upload: Encodable { let logs: [SessionLog], weights: [String: Double] }
    struct Answer: Decodable { let database: String, weeks: [Week], logs: [SessionLog] }

    static func saved() -> Mac? {
        let env = ProcessInfo.processInfo.environment
        if let url = env["VIBE_URL"].flatMap(URL.init), let key = env["VIBE_KEY"] {
            let mac = Mac(url: url, key: key)
            mac.save()
            return mac
        }
        var out: AnyObject?
        let q = item.merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(Mac.self, from: data)
    }
    private static let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "mac"]
    private func save() {
        SecItemDelete(Mac.item as CFDictionary)
        let new: [String: Any] = [kSecValueData as String: (try? JSONEncoder().encode(self)) ?? Data(),
                                  kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        let status = SecItemAdd(Mac.item.merging(new) { $1 } as CFDictionary, nil)
        if status != errSecSuccess { NSLog("keychain: \(status)") }
    }

    /// Sends the results and gets every plan and result back, once the Mac has saved them.
    func sync(_ u: Upload) async throws -> Answer { try JSON.decoder.decode(Answer.self, from: await send("sync", JSON.encoder.encode(u))) }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    private func send(_ path: String, _ body: Data?) async throws -> Data {
        var r = URLRequest(url: url.appending(path: path))
        r.httpMethod = body == nil ? "GET" : "POST"
        r.httpBody = body
        r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await Mac.session.data(for: r) } catch let e as URLError {
            NSLog("mac: \(e.code.rawValue)")
            throw Problem(errorDescription: "Can't reach your Mac. Check that it's awake, the receiver is running, and Tailscale is on. (\(e.code.rawValue))")
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let said = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw Problem(errorDescription: said ?? "Your Mac answered with error \(code).")
        }
        return data
    }
}
