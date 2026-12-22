import SwiftUI

/// 提到: searches members with the app's own search (`search_v3`, `t=people`) and hands back the one picked.
struct MentionPickerView: View {
    var onPick: (Person) -> Void

    @Environment(\.zhihu) private var zhihu
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var people: [Person] = []
    @State private var isSearching = false
    @State private var failed = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Palette.secondary)
                    TextField("搜索用户", text: $query)
                        .font(Typo.sans(15))
                        .focused($fieldFocused)
                        .submitLabel(.search)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(Palette.chip, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Button("取消") { dismiss() }
                    .font(Typo.sans(15))
                    .foregroundStyle(Palette.ink)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.vertical, 10)
            Rectangle().fill(Palette.hairline).frame(height: 0.5)
            results
        }
        .background(Palette.background)
        .onAppear { fieldFocused = true }
        .task(id: query) { await search() }
        .swipeRightToDismissSheet()
    }

    @ViewBuilder
    private var results: some View {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            message("输入名字，选择要提到的人")
        } else if people.isEmpty {
            if isSearching {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                Spacer()
            } else {
                message(failed ? "搜索失败，请稍后再试" : "没有找到相关用户")
            }
        } else {
            List(people) { person in
                Button {
                    onPick(person)
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        AvatarView(author: Author(id: person.id, urlToken: person.urlToken, name: person.name, avatarURL: person.avatarURL), size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(person.name).font(Typo.sans(15, weight: .semibold)).foregroundStyle(Palette.ink)
                            if !person.headline.isEmpty {
                                Text(person.headline).font(Typo.meta).foregroundStyle(Palette.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Palette.background)
                .listRowSeparatorTint(Palette.hairline)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private func message(_ text: String) -> some View {
        VStack {
            Text(text).font(Typo.meta).foregroundStyle(Palette.secondary).padding(.top, 40)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { people = []; return }
        // Debounce typing.
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            let page = try await zhihu.search(query: text, type: .people, sort: .default, time: .any, next: nil)
            guard !Task.isCancelled else { return }
            failed = false
            people = page.items.compactMap { result in
                if case .person(let person) = result, !person.id.isEmpty, !person.urlToken.isEmpty { return person }
                return nil
            }
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
            people = []
        }
    }
}
