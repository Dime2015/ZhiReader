import SwiftUI

/// Pushed from 过滤与屏蔽: blocked users or topics, swipe a row to unblock it.
struct FilterBlockedListView: View {
    enum Kind {
        case users, topics
    }

    var kind: Kind
    @Environment(AppSettings.self) private var settings

    var body: some View {
        let items = kind == .users ? settings.filter.blockedUserTokens : settings.filter.blockedTopicIDs
        Group {
            if items.isEmpty {
                StateMessage(title: kind == .users ? "没有屏蔽的用户" : "没有屏蔽的话题")
            } else {
                List {
                    ForEach(items, id: \.self) { item in
                        Text(kind == .users ? item : settings.filter.topicDisplayName(for: item))
                            .font(.system(size: 14))
                            .foregroundStyle(Palette.ink)
                    }
                    .onDelete(perform: delete)
                    .listRowBackground(Palette.surface)
                }
                .scrollContentBackground(.hidden)
            }
        }
        .background(Palette.groupedBackground.ignoresSafeArea())
        .navigationTitle(kind == .users ? "屏蔽的用户" : "屏蔽的话题")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func delete(at offsets: IndexSet) {
        switch kind {
        case .users:
            let tokens = offsets.map { settings.filter.blockedUserTokens[$0] }
            for token in tokens { settings.filter.remove(.author(token: token)) }
        case .topics:
            let ids = offsets.map { settings.filter.blockedTopicIDs[$0] }
            for id in ids { settings.filter.remove(.topic(id: id)) }
        }
    }
}
