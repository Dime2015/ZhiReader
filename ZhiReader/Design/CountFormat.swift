import Foundation

/// The one way counts are written inside the app's own screens:
/// < 1 万 → grouped digits ("3,402"); < 1 亿 → "1.2 万" (".0" dropped); ≥ 1 亿 → "2.3 亿". Rounds half up.
enum CountFormat {
    static func string(_ n: Int) -> String {
        let value = n.magnitude
        let sign = n < 0 ? "-" : ""
        if value < 1_000 {
            return "\(n)"
        }
        if value < 10_000 {
            let hi = value / 1_000
            let lo = value % 1_000
            let pad = lo < 10 ? "00" : (lo < 100 ? "0" : "")
            return "\(sign)\(hi),\(pad)\(lo)"
        }
        // Tenths of 万, rounded half up; 9999.95 万 and up reads as 亿.
        let wanTenths = (value * 10 + 5_000) / 10_000
        if value < 100_000_000, wanTenths < 100_000 {
            return sign + decimal(wanTenths) + " 万"
        }
        let yiTenths = (value * 10 + 50_000_000) / 100_000_000
        return sign + decimal(yiTenths) + " 亿"
    }

    /// For tight spots (list footers, like counts): 999, 1.6k, 2.3w, 128w, 1.2亿. Rounded half up;
    /// a value that would round to 10k reads as 1w.
    static func short(_ n: Int) -> String {
        let value = n.magnitude
        let sign = n < 0 ? "-" : ""
        if value < 1_000 { return sign + "\(value)" }
        let kTenths = (value * 10 + 500) / 1_000
        if value < 10_000, kTenths < 100 { return sign + decimal(kTenths) + "k" }
        let wTenths = (value * 10 + 5_000) / 10_000
        if wTenths < 100_000 {
            return sign + (wTenths >= 1_000 ? "\(wTenths / 10)" : decimal(wTenths)) + "w"
        }
        let yiTenths = (value * 10 + 50_000_000) / 100_000_000
        return sign + decimal(yiTenths) + "亿"
    }

    /// 12 → "1.2", 20 → "2".
    private static func decimal(_ tenths: UInt) -> String {
        tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
    }
}
