import SwiftUI

/// What opened the composer: the text field (keyboard first) or the sticker button (stickers first).
struct CommentComposerRequest: Identifiable, Equatable {
    var id = UUID()
    var ref: ContentRef
    var startsWithStickers = false
}

/// Write-a-comment panel that rides the keyboard (or the sticker panel that replaces it), over a dimmed
/// page. Tapping the dimmed area closes it and keeps the draft.
struct CommentComposerOverlay: View {
    var request: CommentComposerRequest
    var onClose: () -> Void
    var onPosted: (Comment) -> Void
    /// Draft and in-flight send live here (one per content, app lifetime), not in this view.
    private let model: CommentComposerModel

    @Environment(\.zhihu) private var zhihu
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var showsStickers = false
    @State private var dragOffset: CGFloat = 0

    /// `draft` is accepted for source compatibility only: the draft now lives in `CommentComposerModel.shared(for:)`.
    init(
        request: CommentComposerRequest,
        draft: Binding<String>? = nil,
        model: CommentComposerModel? = nil,
        onClose: @escaping () -> Void,
        onPosted: @escaping (Comment) -> Void
    ) {
        self.request = request
        self.model = model ?? CommentComposerModel.shared(for: request.ref)
        self.onClose = onClose
        self.onPosted = onPosted
    }

    private var canSend: Bool { model.canSend }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture { onClose() }
                .accessibilityLabel("关闭")
                .accessibilityAddTraits(.isButton)

            VStack(spacing: 0) {
                editor
                if showsStickers {
                    stickerPanel
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .background(Palette.surface.ignoresSafeArea(edges: .bottom))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 16, topTrailingRadius: 16, style: .continuous))
            .offset(y: dragOffset)
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        guard value.translation.height > 0 else { return }
                        dragOffset = value.translation.height
                    }
                    .onEnded { value in
                        if value.translation.height > 70 || value.predictedEndTranslation.height > 130 {
                            focused = false
                            onClose()
                        } else {
                            withAnimation(Motion.anim(Motion.interactive, reduceMotion: reduceMotion)) {
                                dragOffset = 0
                            }
                        }
                    }
            )
        }
        .animation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion), value: showsStickers)
        .onAppear {
            if request.startsWithStickers {
                showsStickers = true
            } else {
                focused = true
            }
        }
    }

    // MARK: Editor

    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("友善地说点什么…", text: Bindable(model).draft, axis: .vertical)
                .font(Typo.body(1))
                .foregroundStyle(Palette.ink)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Palette.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .onChange(of: focused) { _, isFocused in
                    if isFocused { showsStickers = false }
                }

            if let errorText = model.errorText {
                Text(errorText)
                    .font(Typo.sans(12))
                    .foregroundStyle(Palette.destructive)
            }

            HStack(spacing: 4) {
                Button(action: onClose) {
                    Text("取消")
                        .font(Typo.sans(14))
                        .foregroundStyle(Palette.secondary)
                        .frame(minWidth: 44, minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("取消，关闭评论输入框")

                Button {
                    if showsStickers {
                        focused = true
                    } else {
                        focused = false
                        showsStickers = true
                    }
                } label: {
                    Image(systemName: showsStickers ? "keyboard" : "face.smiling")
                        .font(.system(size: 21, weight: .light))
                        .foregroundStyle(Palette.secondary)
                        .frame(width: 40, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showsStickers ? "切换到键盘" : "表情")

                Spacer()

                Button(action: send) {
                    Group {
                        if model.isSending {
                            ProgressView().controlSize(.small).tint(Palette.onBlue)
                        } else {
                            Text("发布")
                        }
                    }
                    .font(Typo.sans(14, weight: .semibold))
                    .foregroundStyle(Palette.onBlue)
                    .frame(width: 64, height: 32)
                    .background(Palette.blue.opacity(canSend || model.isSending ? 1 : 0.35), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    // MARK: Stickers

    private var stickerPanel: some View {
        CommentStickerGrid { code in
            model.draft += code
        }
    }

    // MARK: Sending

    private func send() {
        model.send(using: zhihu, onPosted: onPosted)
    }
}

private struct CommentStickerGrid: View, Equatable {
    var onPick: (String) -> Void

    static func == (lhs: CommentStickerGrid, rhs: CommentStickerGrid) -> Bool { true }

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 8)

    var body: some View {
        ScrollView {
            LazyVGrid(columns: Self.columns, spacing: 10) {
                ForEach(ZhihuEmoji.all, id: \.code) { sticker in
                    Button {
                        onPick(sticker.code)
                    } label: {
                        Image(sticker.asset)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 32, height: 32)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(sticker.code.trimmingCharacters(in: CharacterSet(charactersIn: "[]")))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
        }
        .frame(height: 250)
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 0.5) }
    }
}
