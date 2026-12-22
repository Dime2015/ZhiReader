import SwiftUI

/// Manual cookie entry: paste `z_c0=…; d_c0=…; …`.
struct LoginCookieSheet: View {
    @Environment(ZhihuSession.self) private var session
    @Environment(\.zhihu) private var zhihu
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorMessage: String?
    /// The `/me` check of the pasted cookies; the sheet stays open until it succeeds.
    @State private var validation: Task<Void, Never>?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("取消") {
                    cancelValidation()
                    dismiss()
                }
                .font(Typo.sans(15))
                .foregroundStyle(Palette.ink)
                Spacer()
                Text("手动填写 Cookie")
                    .font(Typo.title(1, weight: .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if validation != nil {
                    ProgressView()
                        .accessibilityLabel("正在验证")
                } else {
                    Button("登录") { submit() }
                        .font(Typo.sans(15, weight: .semibold))
                        .foregroundStyle(canSubmit ? Palette.blue : Palette.secondary)
                        .disabled(!canSubmit)
                }
            }
            .padding(.horizontal, Metrics.gutter)
            .frame(height: 48)
            Divider().overlay(Palette.hairline)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("zhihu.com 的 Cookie，需含 z_c0 和 d_c0")
                        .font(Typo.sans(12.5))
                        .lineSpacing(3)
                        .foregroundStyle(Palette.secondary)

                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $text)
                            .font(.system(size: 13, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .focused($focused)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .frame(minHeight: 220)
                            .padding(6)
                        if text.isEmpty {
                            Text("z_c0=…; d_c0=…; _xsrf=…")
                                .font(.system(size: 13, design: .monospaced))
                                .foregroundStyle(Palette.tertiary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 14)
                                .allowsHitTesting(false)
                        }
                    }
                    .background(Palette.groupedBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(errorMessage == nil ? Palette.hairline : Palette.destructive, lineWidth: 1)
                    )

                    if let errorMessage {
                        Text(errorMessage)
                            .font(Typo.sans(12))
                            .foregroundStyle(Palette.destructive)
                    }

                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "lock")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.top, 3)
                            .accessibilityHidden(true)
                        Text("Cookie 只保存在这台 iPhone 的钥匙串里。")
                            .font(Typo.sans(11))
                    }
                    .foregroundStyle(Palette.secondary)
                }
                .padding(Metrics.gutter)
            }
        }
        .background(Palette.background.ignoresSafeArea())
        .swipeRightToDismissSheet(enabled: validation == nil)
        .onChange(of: text) { _, _ in errorMessage = nil }
        .onAppear { focused = true }
        .onDisappear { cancelValidation() }
    }

    private var canSubmit: Bool {
        validation == nil && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        guard validation == nil else { return }
        let cookies = LoginCookieParser.parse(text)
        guard let z = cookies["z_c0"], !z.isEmpty else {
            errorMessage = "没有找到 z_c0，请检查是否复制完整。"
            return
        }
        errorMessage = nil
        focused = false
        // Check the cookies with /me before logging in; the session state stays logged out meanwhile.
        session.beginTrialLogin(cookies: cookies)
        validation = Task {
            do {
                _ = try await zhihu.me()
                guard !Task.isCancelled else { return }
                session.completeLogin(cookies: cookies)
                validation = nil
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }
                session.cancelTrialLogin()
                validation = nil
                errorMessage = LoginCookieParser.validationMessage(for: error)
            }
        }
    }

    private func cancelValidation() {
        guard let task = validation else { return }
        task.cancel()
        validation = nil
        session.cancelTrialLogin()
    }
}

enum LoginCookieParser {
    /// Parses `name=value; name2=value2` (optionally prefixed with `Cookie:`, may span lines).
    static func parse(_ raw: String) -> [String: String] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("cookie:") {
            s = String(s.dropFirst("cookie:".count))
        }
        var result: [String: String] = [:]
        let parts = s.split(whereSeparator: { $0 == ";" || $0 == "\n" || $0 == "\r" })
        for part in parts {
            let piece = part.trimmingCharacters(in: .whitespaces)
            guard let eq = piece.firstIndex(of: "=") else { continue }
            let name = piece[..<eq].trimmingCharacters(in: .whitespaces)
            let value = piece[piece.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !value.isEmpty else { continue }
            // A pasted Set-Cookie line also carries attributes; they are not cookies.
            guard !attributeNames.contains(name.lowercased()) else { continue }
            result[name] = value
        }
        return result
    }

    /// Set-Cookie attribute names (lowercased).
    static let attributeNames: Set<String> = [
        "path", "domain", "expires", "max-age", "secure", "httponly", "samesite", "priority", "partitioned",
    ]

    /// Inline message when the `/me` check of pasted cookies fails.
    static func validationMessage(for error: Error) -> String {
        if let zhihuError = error as? ZhihuError {
            switch zhihuError {
            case .notLoggedIn, .http(401, _):
                return "Cookie 无效或已过期，请重新复制后再试。"
            default:
                break
            }
        }
        return "暂时无法验证 Cookie：\(error.userMessage)"
    }
}
