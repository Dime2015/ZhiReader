import SwiftUI

/// Width-driven responsive layout classes. Measured from the active window container so
/// iPad Split View / Slide Over and orientation changes adapt smoothly without relying on
/// coarse trait classes. iPhones always resolve to `.compact`.
enum LayoutMode: String, Equatable, Sendable {
    case compact
    case mediumPortrait
    case wideLandscape
}

/// Preferred horizontal measure for the reader column on iPad.
enum PadReadingWidth: String, CaseIterable, Identifiable, Codable, Sendable {
    case standard
    case wide

    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: "适中"
        case .wide: "宽"
        }
    }

    var browseMeasure: CGFloat {
        switch self {
        case .standard: 600
        case .wide: 680
        }
    }

    var commentsMeasure: CGFloat {
        switch self {
        case .standard: 580
        case .wide: 640
        }
    }

    var focusMeasure: CGFloat {
        switch self {
        case .standard: 640
        case .wide: 720
        }
    }
}

/// Active two-pane stage arrangement on wide iPad screens.
enum PadStageMode: String, Equatable, Sendable {
    case browseAndRead
    case readAndComments
    case focusRead
}

/// Resolved window metrics shared through `@Environment(\.layoutMetrics)`.
struct LayoutMetrics: Equatable, Sendable {
    var mode: LayoutMode
    var containerWidth: CGFloat
    var isPadIdiom: Bool

    static let railWidth: CGFloat = 80
    static let homeListWidth: CGFloat = 376
    static let standardListWidth: CGFloat = 388
    static let wideListWidth: CGFloat = 400
    static let commentsPaneWidth: CGFloat = 400
    static let portraitContentMaxWidth: CGFloat = 640
    static let portraitReaderMaxWidth: CGFloat = 620
    static let writeSheetSize = CGSize(width: 680, height: 640)
    static let settingsSheetSize = CGSize(width: 560, height: 700)

    static let compactDefault = LayoutMetrics(mode: .compact, containerWidth: 393, isPadIdiom: false)

    static func resolve(width: CGFloat, isPadIdiom: Bool) -> LayoutMetrics {
        guard isPadIdiom else {
            return LayoutMetrics(mode: .compact, containerWidth: width, isPadIdiom: false)
        }
        let mode: LayoutMode
        if width >= 960 {
            mode = .wideLandscape
        } else if width >= 600 {
            mode = .mediumPortrait
        } else {
            mode = .compact
        }
        return LayoutMetrics(mode: mode, containerWidth: width, isPadIdiom: true)
    }

    /// Maximum width of the reading measure for the current stage and width preference.
    /// Returns `nil` in `.compact` so iPhone / narrow Split View fills available width.
    func readingMaxWidth(stage: PadStageMode, preference: PadReadingWidth) -> CGFloat? {
        switch mode {
        case .compact:
            return nil
        case .mediumPortrait:
            return Self.portraitReaderMaxWidth
        case .wideLandscape:
            switch stage {
            case .browseAndRead: return preference.browseMeasure
            case .readAndComments: return preference.commentsMeasure
            case .focusRead: return preference.focusMeasure
            }
        }
    }
}

private struct LayoutMetricsKey: EnvironmentKey {
    static let defaultValue = LayoutMetrics.compactDefault
}

extension EnvironmentValues {
    var layoutMetrics: LayoutMetrics {
        get { self[LayoutMetricsKey.self] }
        set { self[LayoutMetricsKey.self] = newValue }
    }
}

extension View {
    /// Centers content within a maximum width when `maxWidth` is provided; otherwise leaves width fluid.
    /// Kept structurally uniform so toggling `maxWidth` on rotation never destroys scroll state.
    func centeredColumn(maxWidth: CGFloat?) -> some View {
        self
            .frame(maxWidth: maxWidth ?? .infinity, alignment: .leading)
            .frame(maxWidth: .infinity)
    }
}
