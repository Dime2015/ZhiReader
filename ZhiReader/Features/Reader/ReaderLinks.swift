import SafariServices
import SwiftUI

/// Maps zhihu.com URLs onto in-app routes.
enum ReaderLinkRouter {
    static func route(for url: URL) -> Route? {
        guard let host = url.host?.lowercased() else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)

        if host == "zhuanlan.zhihu.com" {
            if parts.count >= 2, parts[0] == "p", isID(parts[1]) { return .article(id: parts[1]) }
            // zhuanlan.zhihu.com/{column} (c_123… or a custom slug)
            if parts.count == 1, !["write", "p", "api"].contains(parts[0]) { return .column(id: parts[0]) }
            return nil
        }
        if host == "daily.zhihu.com" {
            if parts.count >= 2, parts[0] == "story", isID(parts[1]) { return .daily(id: parts[1]) }
            return nil
        }
        guard host == "zhihu.com" || host.hasSuffix(".zhihu.com") else { return nil }

        if let index = parts.firstIndex(of: "answer"), index + 1 < parts.count, isID(parts[index + 1]) {
            return .answer(id: parts[index + 1])
        }
        guard parts.count >= 2 else { return nil }
        switch parts[0] {
        case "question" where isID(parts[1]): return .question(id: parts[1])
        case "people", "org": return .person(urlToken: parts[1])
        case "pin" where isID(parts[1]): return .pin(id: parts[1])
        case "topic" where isID(parts[1]): return .topic(id: parts[1])
        case "column": return .column(id: parts[1])
        case "p" where isID(parts[1]): return .article(id: parts[1])
        default: return nil
        }
    }

    private static func isID(_ string: String) -> Bool {
        !string.isEmpty && string.allSatisfy(\.isNumber)
    }
}

/// Destination for in-text links. Mirrors the subset of `Route` a link can produce;
/// the surrounding stack still owns all further navigation.
struct ReaderRouteDestination: View {
    var route: Route

    var body: some View {
        switch route {
        case .answer(let id): ReaderView(source: .answer(id))
        case .article(let id): ReaderView(source: .article(id))
        case .daily(let id): ReaderView(source: .daily(id))
        case .question(let id): QuestionView(questionID: id)
        case .pin(let id): PinView(pinID: id)
        case .person(let token): PersonView(urlToken: token)
        case .topic(let id): TopicView(topicID: id)
        case .column(let id): ColumnView(columnID: id)
        default: EmptyView()
        }
    }
}

/// In-app Safari for everything that isn't Zhihu content.
struct ReaderSafariView: UIViewControllerRepresentable {
    var url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.dismissButtonStyle = .close
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct ReaderWebLink: Identifiable {
    var url: URL
    var id: String { url.absoluteString }
}
