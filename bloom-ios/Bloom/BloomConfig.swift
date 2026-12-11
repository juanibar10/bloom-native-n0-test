import Foundation
import WebKit

/// The one origin Bloom iOS trusts. It comes from Info.plist (`BloomOrigin`), written into the IPA on the signing PC.
/// Only an https origin without credentials is accepted; the placeholder (`*.invalid`) means "not configured".
struct BloomConfig {
    let origin: URL
    let host: String
    let port: Int

    static var containerVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }
    static var containerBuild: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }

    static func load() -> BloomConfig? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "BloomOrigin") as? String,
              let parts = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme?.lowercased() == "https",
              let host = parts.host?.lowercased(), !host.isEmpty, !host.hasSuffix(".invalid"),
              parts.user == nil, parts.password == nil,
              parts.path.isEmpty || parts.path == "/",
              parts.query == nil, parts.fragment == nil
        else { return nil }
        var base = URLComponents()
        base.scheme = "https"
        base.host = host
        if let p = parts.port, p != 443 { base.port = p }
        base.path = "/"
        guard let origin = base.url else { return nil }
        return BloomConfig(origin: origin, host: host, port: parts.port ?? 443)
    }

    func isSameOrigin(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.lowercased() == host && (url.port ?? 443) == port
    }

    func isSameOrigin(_ origin: WKSecurityOrigin) -> Bool {
        origin.protocol.lowercased() == "https" && origin.host.lowercased() == host && (origin.port == 0 ? 443 : origin.port) == port
    }
}
