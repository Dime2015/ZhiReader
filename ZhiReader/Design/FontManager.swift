import CoreText
import SwiftUI

/// iOS ships Songti / Kaiti as on-demand system fonts. This downloads them once and
/// exposes SwiftUI fonts that fall back to PingFang until the download finishes.
@Observable
final class FontManager {
    static let shared = FontManager()

    enum Family: String, CaseIterable, Identifiable, Codable {
        case song, kai, sans
        var id: String { rawValue }

        var label: String {
            switch self {
            case .song: "宋体"
            case .kai: "楷体"
            case .sans: "苹方"
            }
        }

        /// PostScript names by weight (regular, bold, black).
        fileprivate var postScriptNames: [String] {
            switch self {
            case .song: ["STSongti-SC-Regular", "STSongti-SC-Bold", "STSongti-SC-Black"]
            case .kai: ["STKaitiSC-Regular", "STKaitiSC-Bold", "STKaitiSC-Black"]
            case .sans: []
            }
        }
    }

    private(set) var available: Set<Family> = [.sans]

    private init() {
        for family in Family.allCases where family != .sans {
            if family.postScriptNames.allSatisfy(Self.isInstalled) {
                available.insert(family)
            }
        }
    }

    /// Families whose last download attempt failed (or finished without the fonts being installed).
    /// Not persisted: every launch calls `downloadIfNeeded()` again, which retries them.
    private(set) var failed: Set<Family> = []
    @ObservationIgnored private var downloading: Set<Family> = []

    /// Kick off downloads for every serif family that isn't on the device yet (and isn't downloading right now).
    func downloadIfNeeded() {
        for family in Family.allCases where !available.contains(family) && family != .sans && !downloading.contains(family) {
            downloading.insert(family)
            failed.remove(family)
            let descriptors = family.postScriptNames.map {
                CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: $0] as CFDictionary)
            } as CFArray
            CTFontDescriptorMatchFontDescriptorsWithProgressHandler(descriptors, nil) { state, _ in
                if state == .didFailWithError {
                    DispatchQueue.main.async { self.failed.insert(family) }
                } else if state == .didFinish {
                    // A failed download also ends with .didFinish, so check the fonts really are there.
                    DispatchQueue.main.async {
                        self.downloading.remove(family)
                        if family.postScriptNames.allSatisfy(Self.isInstalled) {
                            self.failed.remove(family)
                            self.available.insert(family)
                        } else {
                            self.failed.insert(family)
                        }
                    }
                }
                return true
            }
        }
    }

    func font(_ family: Family, size: CGFloat, weight: Font.Weight = .regular) -> Font {
        guard family != .sans, available.contains(family) else {
            return .system(size: size, weight: weight)
        }
        let names = family.postScriptNames
        let name: String
        switch weight {
        case .black, .heavy: name = names[2]
        case .bold, .semibold: name = names[1]
        default: name = names[0]
        }
        return .custom(name, fixedSize: size)
    }

    /// UIKit variant, used by the reader's attributed text.
    func uiFont(_ family: Family, size: CGFloat, bold: Bool = false) -> UIFont {
        if family != .sans, available.contains(family),
           let font = UIFont(name: family.postScriptNames[bold ? 1 : 0], size: size) {
            return font
        }
        return .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
    }

    private static func isInstalled(_ name: String) -> Bool {
        let font = CTFontCreateWithName(name as CFString, 12, nil)
        return (CTFontCopyPostScriptName(font) as String) == name
    }
}
