import SwiftUI

/// 设置: appearance, reading and list typography, link opening, filters, history, storage, account, about.
/// Pushed via `Route.settings`; it draws its own header (back chevron + bold title) and cards.
struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ZhihuSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private let history = LocalHistoryStore.shared
    @State private var cacheBytes = 0
    @State private var confirmClearHistory = false
    @State private var confirmLogout = false

    private static let sourceURL = URL(string: "https://github.com/zly2006/zhihu-plus-plus")!
    private static let licenseURL = URL(string: "https://www.gnu.org/licenses/agpl-3.0.html")!
    private static let sample = "清晨的图书馆很安静，阳光斜斜地落在书页上。一行一行读下去，时间好像也慢了下来。"

    var body: some View {
        @Bindable var settings = settings
        VStack(spacing: 0) {
            SettingsHeader(title: "设置") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SettingsSection(title: "外观") {
                        SettingsAppearanceCard()
                    }
                    readingSection(settings: $settings)
                    listSection(settings: $settings)
                    filterSection
                    historySection(settings: $settings)
                    storageSection
                    accountSection
                    aboutSection
                }
                .padding(.horizontal, Metrics.gutter)
                .padding(.top, 8)
                .padding(.bottom, 36)
                .centeredColumn(maxWidth: UIDevice.current.userInterfaceIdiom == .pad ? LayoutMetrics.portraitContentMaxWidth : nil)
            }
        }
        .background(Palette.groupedBackground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            let bytes = await Task.detached(priority: .utility) { ImageCacheStore.diskUsage }.value
            cacheBytes = bytes
        }
        .confirmationDialog("清除本机历史记录？", isPresented: $confirmClearHistory, titleVisibility: .visible) {
            Button("清除本机历史", role: .destructive) { history.clear() }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("退出登录", isPresented: $confirmLogout, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { session.logout() }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: 阅读

    private func readingSection(settings: Bindable<AppSettings>) -> some View {
        let reader = settings.wrappedValue
        let theme = reader.readerTheme
        return SettingsSection(title: "阅读") {
            VStack(alignment: .leading, spacing: 8) {
                Text(Self.sample)
                    .font(FontManager.shared.font(reader.readerFont, size: reader.readerFontSize))
                    .foregroundStyle(theme.text)
                    .lineSpacing(max(0, reader.readerFontSize * (reader.readerLineSpacing - 1.2)))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(theme.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Palette.hairline, lineWidth: 1))
                    .accessibilityLabel("排版预览")
            }
            .padding(.horizontal, SettingsMetrics.inset)
            .padding(.top, 12)
            .padding(.bottom, 10)
            SettingsDivider()
            SettingsFontRow(title: "字体", selection: settings.readerFont)
            SettingsDivider()
            SettingsRow("字号") {
                SettingsStepper(
                    value: settings.readerFontSize, range: reader.readerFontSizeRange, step: 1,
                    glyphFont: { FontManager.shared.font(reader.readerFont, size: $0) },
                    accessibilityName: "阅读字号"
                )
            }
            SettingsDivider()
            SettingsRow("行距") {
                HStack(spacing: 6) {
                    ForEach(Self.leadings, id: \.value) { option in
                        SettingsChip(selected: abs(reader.readerLineSpacing - option.value) < 0.01, accessibilityLabel: option.label) {
                            settings.wrappedValue.readerLineSpacing = option.value
                        } label: {
                            Text(option.label).font(Typo.sans(13, weight: abs(reader.readerLineSpacing - option.value) < 0.01 ? .semibold : .regular))
                        }
                    }
                }
            }
            if reader.isPad {
                SettingsDivider()
                SettingsRow("页宽") {
                    HStack(spacing: 6) {
                        ForEach(PadReadingWidth.allCases) { option in
                            SettingsChip(selected: reader.padReadingWidth == option, accessibilityLabel: option.label) {
                                settings.wrappedValue.padReadingWidth = option
                            } label: {
                                Text(option.label).font(Typo.sans(13, weight: reader.padReadingWidth == option ? .semibold : .regular))
                            }
                        }
                    }
                }
            }
            SettingsDivider()
            SettingsRow("链接打开方式") {
                HStack(spacing: 6) {
                    ForEach(LinkOpenMode.allCases) { mode in
                        SettingsChip(selected: reader.linkOpenMode == mode, accessibilityLabel: mode.label) {
                            settings.wrappedValue.linkOpenMode = mode
                        } label: {
                            Text(mode.label).font(Typo.sans(13, weight: reader.linkOpenMode == mode ? .semibold : .regular))
                        }
                    }
                }
            }
            SettingsDivider()
            SettingsToggleRow(
                title: "阅读时保持屏幕常亮",
                caption: "仅前台阅读页生效，离开或切后台自动恢复",
                isOn: settings.keepScreenAwakeWhileReading
            )
        }
    }

    private static let leadings: [(value: Double, label: String)] = [(1.55, "紧凑"), (1.75, "标准"), (2.0, "宽松")]

    // MARK: 列表

    private func listSection(settings: Bindable<AppSettings>) -> some View {
        SettingsSection(title: "列表") {
            SettingsListPreview(showsThumbnail: settings.wrappedValue.showThumbnails)
                .padding(.horizontal, SettingsMetrics.inset)
                .padding(.top, 12)
                .padding(.bottom, 10)
            SettingsDivider()
            SettingsFontRow(title: "标题字体", selection: settings.listTitleFont)
            SettingsDivider()
            SettingsRow("标题字号") {
                SettingsStepper(value: settings.listTitleSize, range: settings.wrappedValue.listTitleSizeRange, step: 1, accessibilityName: "标题字号")
            }
            SettingsDivider()
            SettingsFontRow(title: "摘要字体", selection: settings.listBodyFont)
            SettingsDivider()
            SettingsRow("摘要字号") {
                SettingsStepper(value: settings.listBodySize, range: settings.wrappedValue.listBodySizeRange, step: 0.5, accessibilityName: "摘要字号")
            }
            SettingsDivider()
            SettingsToggleRow(title: "显示缩略图", isOn: settings.showThumbnails)
        }
    }

    // MARK: 内容过滤

    private var filterSection: some View {
        SettingsSection(title: "内容过滤") {
            SettingsNavRow(title: "过滤与屏蔽", value: filterSummary, route: .filterSettings)
        }
    }

    private var filterSummary: String {
        let filter = settings.filter
        return "屏蔽词 \(filter.keywords.count) · 用户 \(filter.blockedUserTokens.count)"
    }

    // MARK: 阅读记录

    private func historySection(settings: Bindable<AppSettings>) -> some View {
        SettingsSection(title: "阅读记录") {
            SettingsToggleRow(title: "同步到知乎云端", isOn: settings.syncReadHistory)
            SettingsDivider()
            SettingsRow("本机历史 \(history.items.count) 条") {
                SettingsCapsuleButton(title: "清除", tone: .red) { confirmClearHistory = true }
                    .disabled(history.items.isEmpty)
            }
        }
    }

    // MARK: 存储

    private var storageSection: some View {
        SettingsSection(title: "存储") {
            SettingsRow("图片缓存 \(ImageCacheStore.format(cacheBytes))") {
                SettingsCapsuleButton(title: "清除", tone: .blue) {
                    ImageCacheStore.clear()
                    // The disk cache is emptied asynchronously; read the size again a moment later.
                    Task {
                        try? await Task.sleep(for: .milliseconds(500))
                        let bytes = await Task.detached(priority: .utility) { ImageCacheStore.diskUsage }.value
                        cacheBytes = bytes
                    }
                }
                .disabled(cacheBytes <= 0)
            }
        }
    }

    // MARK: 账号

    private var accountSection: some View {
        SettingsSection(title: "账号") {
            let me = session.isLoggedIn ? session.me : nil
            HStack(spacing: 12) {
                AvatarView(
                    author: Author(id: me?.id ?? "", urlToken: me?.urlToken ?? "", name: me?.name ?? "我", avatarURL: me?.avatarURL),
                    size: 38
                )
                Text(session.isLoggedIn ? (me?.name ?? "我的账号") : "未登录")
                    .font(Typo.sans(14.5, weight: .semibold))
                    .foregroundStyle(session.isLoggedIn ? Palette.ink : Palette.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if session.isLoggedIn {
                    SettingsCapsuleButton(title: "退出登录", tone: .red) { confirmLogout = true }
                } else {
                    SettingsCapsuleButton(title: "登录", tone: .blue) { session.requireLogin() }
                }
            }
            .padding(.horizontal, SettingsMetrics.inset)
            .padding(.vertical, 10)
            .frame(minHeight: 58)
        }
    }

    // MARK: 关于

    private var aboutSection: some View {
        SettingsSection(title: "关于") {
            HStack(spacing: 12) {
                Image("IconPreviewLight")
                    .resizable()
                    .frame(width: 52, height: 52)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Palette.hairline, lineWidth: 1))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("知读 \(Self.appVersion)")
                        .font(Typo.sans(15, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                    Text("无广告的知乎阅读器，基于 Zhihu++")
                        .font(Typo.sans(12))
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, SettingsMetrics.inset)
            .padding(.vertical, 14)
            SettingsDivider()
            SettingsLinkRow(title: "AGPL-3.0 许可") { openURL(Self.licenseURL) }
            SettingsDivider()
            SettingsLinkRow(title: "致谢 Zhihu++") { openURL(Self.sourceURL) }
        }
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
    }
}

/// Reusable modal settings stack with full-screen swipe-back on pushed subpages and
/// right-swipe dismiss at the root.
struct SettingsSheetStack: View {
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            SettingsView()
                .withRoutes()
                .fullScreenSwipeBack()
        }
        .swipeRightToDismissSheet(enabled: path.isEmpty)
    }
}
