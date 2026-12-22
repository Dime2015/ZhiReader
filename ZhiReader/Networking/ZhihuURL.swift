import Foundation

/// URL construction helpers. Query strings are percent-encoded here so that what we sign
/// is byte-identical to what goes on the wire.
enum ZhihuURL {
    private static let unreserved: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~*")
        return set
    }()

    static func encode(_ string: String, spaceAsPlus: Bool = false) -> String {
        let encoded = string.addingPercentEncoding(withAllowedCharacters: unreserved) ?? string
        return spaceAsPlus ? encoded.replacingOccurrences(of: "%20", with: "+") : encoded
    }

    static func encodePathComponent(_ string: String) -> String {
        string.addingPercentEncoding(withAllowedCharacters: unreserved) ?? string
    }

    static func make(_ base: String, query: [(String, String)] = [], spaceAsPlus: Bool = false) -> URL {
        var string = base
        if !query.isEmpty {
            string += (base.contains("?") ? "&" : "?")
            string += query.map { "\(encode($0.0))=\(encode($0.1, spaceAsPlus: spaceAsPlus))" }.joined(separator: "&")
        }
        return URL(string: string) ?? URL(string: "https://www.zhihu.com/")!
    }

    /// Lenient parse of a server-provided URL string; upgrades http to https.
    static func parse(_ string: String?) -> URL? {
        guard var s = string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if s.hasPrefix("//") { s = "https:" + s }
        if s.hasPrefix("http://") { s = "https://" + s.dropFirst("http://".count) }
        if let url = URL(string: s) { return url }
        var allowed = CharacterSet.urlQueryAllowed
        allowed.formUnion(.urlPathAllowed)
        allowed.insert(charactersIn: "%#")
        return s.addingPercentEncoding(withAllowedCharacters: allowed).flatMap(URL.init(string:))
    }

    /// Sets (replaces) the `include` query item, keeping the other items untouched.
    static func settingInclude(_ url: URL, _ include: String) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var items = (components.percentEncodedQuery ?? "")
            .split(separator: "&", omittingEmptySubsequences: true)
            .map(String.init)
            .filter { !$0.hasPrefix("include=") }
        items.append("include=\(encode(include))")
        components.percentEncodedQuery = items.joined(separator: "&")
        return components.url ?? url
    }

    /// Adds query items only if the key isn't already present.
    static func addingIfMissing(_ url: URL, _ query: [(String, String)]) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var existing = components.percentEncodedQuery ?? ""
        for (key, value) in query where !existing.split(separator: "&").contains(where: { $0.hasPrefix("\(key)=") }) {
            if !existing.isEmpty { existing += "&" }
            existing += "\(encode(key))=\(encode(value))"
        }
        components.percentEncodedQuery = existing.isEmpty ? nil : existing
        return components.url ?? url
    }

    /// Normalises `paging.next` (https, and the internal host topic feeds sometimes return).
    static func nextPage(_ string: String?) -> URL? {
        guard let url = parse(string) else { return nil }
        guard let host = url.host else { return url }
        if host == "www.zhihu.com" || host == "api.zhihu.com" || host == "news-at.zhihu.com" || host.hasSuffix(".zhihu.com") {
            return url
        }
        // Internal hosts (e.g. 172.16.x.x:80/...) → public API path.
        var path = url.path
        if let r = path.range(of: "/api/") {
            path = String(path[r.lowerBound...])
        } else if path.hasPrefix("/v5.1") {
            path = "/api" + path
        } else {
            path = "/api/v4" + path
        }
        var out = "https://www.zhihu.com" + path
        if let q = url.query { out += "?" + q }
        return URL(string: out)
    }
}
