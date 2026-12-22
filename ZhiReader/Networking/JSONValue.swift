import Foundation

/// Tolerant dynamic JSON: any missing key/index yields an empty value instead of throwing.
struct JSONValue {
    let raw: Any?

    init(_ raw: Any?) {
        self.raw = raw is NSNull ? nil : raw
    }

    init(data: Data) throws {
        guard !data.isEmpty else { self.init(nil); return }
        let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        self.init(object)
    }

    init(jsonString: String) {
        if let data = jsonString.data(using: .utf8), let value = try? JSONValue(data: data) {
            self = value
        } else {
            self.init(nil)
        }
    }

    subscript(key: String) -> JSONValue {
        guard let dict = raw as? [String: Any] else { return JSONValue(nil) }
        return JSONValue(dict[key])
    }

    subscript(index: Int) -> JSONValue {
        guard let array = raw as? [Any], array.indices.contains(index) else { return JSONValue(nil) }
        return JSONValue(array[index])
    }

    /// Dotted path lookup, e.g. `json.at("question.author.name")`.
    func at(_ path: String) -> JSONValue {
        path.split(separator: ".").reduce(self) { $0[String($1)] }
    }

    var exists: Bool { raw != nil }

    var string: String? { raw as? String }
    var stringValue: String { string ?? "" }

    /// Non-blank string, else nil.
    var nonEmptyString: String? {
        guard let s = string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return s
    }

    /// IDs are sometimes strings and sometimes numbers.
    var idString: String? {
        if let s = raw as? String { return s.isEmpty ? nil : s }
        if let n = raw as? NSNumber, !Self.isBool(n) { return n.stringValue }
        return nil
    }

    var int: Int? {
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String { return Int(s) }
        return nil
    }
    var intValue: Int { int ?? 0 }

    var double: Double? {
        if let n = raw as? NSNumber { return n.doubleValue }
        if let s = raw as? String { return Double(s) }
        return nil
    }

    var bool: Bool? {
        if let n = raw as? NSNumber { return n.boolValue }
        if let s = raw as? String { return ["true", "1"].contains(s.lowercased()) }
        return nil
    }
    var boolValue: Bool { bool ?? false }

    var array: [JSONValue] {
        (raw as? [Any])?.map { JSONValue($0) } ?? []
    }

    var dictionary: [String: JSONValue] {
        (raw as? [String: Any])?.mapValues { JSONValue($0) } ?? [:]
    }

    var isArray: Bool { raw is [Any] }
    var isObject: Bool { raw is [String: Any] }

    /// "Meaningful" per the ad rules: non-empty string, true, any number, non-empty collection.
    var isMeaningful: Bool {
        switch raw {
        case nil: return false
        case let s as String: return !s.trimmingCharacters(in: .whitespaces).isEmpty
        case let a as [Any]: return !a.isEmpty
        case let d as [String: Any]: return !d.isEmpty
        case let n as NSNumber: return Self.isBool(n) ? n.boolValue : true
        default: return true
        }
    }

    /// Seconds (or milliseconds) since epoch → Date.
    var date: Date? {
        guard var seconds = double, seconds > 0 else { return nil }
        if seconds > 1e11 { seconds /= 1000 }
        return Date(timeIntervalSince1970: seconds)
    }

    private static func isBool(_ n: NSNumber) -> Bool {
        CFGetTypeID(n) == CFBooleanGetTypeID()
    }
}
