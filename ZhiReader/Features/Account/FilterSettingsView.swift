import SwiftUI

/// 过滤与屏蔽: auto-hide switches, vote threshold, keyword chips and blocked lists.
struct FilterSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var newKeyword = ""
    @State private var keywordError: String?

    var body: some View {
        @Bindable var settings = settings
        List {
            Section {
                filterToggle("广告、带货", systemImage: "megaphone", isOn: $settings.filter.hideAds)
                filterToggle("盐选与付费", systemImage: "lock", isOn: $settings.filter.hidePaid)
                filterToggle("“私信我”“看主页”", systemImage: "arrow.turn.up.right", isOn: $settings.filter.hidePromotion)
                filterToggle("视频", systemImage: "play.rectangle", isOn: $settings.filter.hideVideo)
                Stepper(value: $settings.filter.minVotes, in: 0...1000, step: 10) {
                    HStack(spacing: 8) {
                        rowLabel("赞同少于", systemImage: "hand.thumbsup")
                        Spacer(minLength: 8)
                        Text(settings.filter.minVotes == 0 ? "不限" : "\(settings.filter.minVotes)")
                            .monospacedDigit()
                            .foregroundStyle(Palette.secondary)
                    }
                    .font(.system(size: 13.5))
                }
            } header: {
                sectionTitle("自动隐藏")
            }
            .listRowBackground(Palette.surface)

            Section {
                VStack(alignment: .leading, spacing: 9) {
                    if !settings.filter.keywords.isEmpty {
                        FilterFlowLayout(spacing: 6) {
                            ForEach(settings.filter.keywords, id: \.self) { word in
                                FilterKeywordChip(text: word) {
                                    settings.filter.remove(.keyword(word))
                                }
                            }
                        }
                    }
                    TextField("添加屏蔽词或正则…", text: $newKeyword)
                        .font(.system(size: 13))
                        .submitLabel(.done)
                        .onSubmit(addKeyword)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(Palette.outline, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        )
                    if let keywordError {
                        Text(keywordError)
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.destructive)
                    }
                }
                .padding(.vertical, 4)
            } header: {
                sectionTitle("屏蔽词 · \(settings.filter.keywords.count)")
            }
            .listRowBackground(Palette.surface)

            Section {
                NavigationLink {
                    FilterBlockedListView(kind: .users)
                } label: {
                    countRow("屏蔽的用户", "\(settings.filter.blockedUserTokens.count) 人")
                }
                NavigationLink {
                    FilterBlockedListView(kind: .topics)
                } label: {
                    countRow("屏蔽的话题", "\(settings.filter.blockedTopicIDs.count) 个")
                }
            } header: {
                sectionTitle("屏蔽对象")
            }
            .listRowBackground(Palette.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Palette.groupedBackground.ignoresSafeArea())
        .navigationTitle("过滤与屏蔽")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Pieces

    private func filterToggle(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            rowLabel(title, systemImage: systemImage)
        }
        .tint(Palette.blue)
    }

    /// Icon in a fixed-width column so every row's text starts at the same place.
    private func rowLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(title)
        }
        .font(.system(size: 13.5))
        .foregroundStyle(Palette.ink)
    }

    private func countRow(_ title: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 13.5))
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .tracking(1)
            .foregroundStyle(Palette.secondary)
    }

    // MARK: Actions

    /// Adds a keyword; `/pattern/` entries are checked as regular expressions first.
    private func addKeyword() {
        let word = newKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty else { return }
        if word.count > 2, word.hasPrefix("/"), word.hasSuffix("/") {
            let pattern = String(word.dropFirst().dropLast())
            guard (try? NSRegularExpression(pattern: pattern)) != nil else {
                keywordError = "正则表达式格式不正确"
                return
            }
        }
        keywordError = nil
        newKeyword = ""
        settings.filter.addKeyword(word)
    }
}

/// Removable keyword pill. Regex entries are shown in monospace.
private struct FilterKeywordChip: View {
    var text: String
    var onDelete: () -> Void

    private var isPattern: Bool {
        text.count > 2 && text.hasPrefix("/") && text.hasSuffix("/")
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(text)
                .font(isPattern ? .system(size: 12, design: .monospaced) : .system(size: 12))
                .foregroundStyle(Palette.ink)
            Button(action: onDelete) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Palette.secondary)
                    .frame(width: 18, height: 18)
                    .padding(13)
                    .contentShape(Rectangle())
                    .padding(-13)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("删除屏蔽词 \(text)")
        }
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .frame(height: 24)
        .background(Palette.chip, in: Capsule())
    }
}
