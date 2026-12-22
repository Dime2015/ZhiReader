import SwiftUI

/// Shown by RootView while `session.state == .loggedOut`.
struct LoginView: View {
    @Environment(ZhihuSession.self) private var session
    @State private var showWebLogin = false
    @State private var showCookieSheet = false
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                LoginMiniIcon()
                    .frame(width: 60, height: 60)
                    .accessibilityHidden(true)
                Text("安静地读知乎")
                    .font(Typo.title(11, weight: .bold))
                    .foregroundStyle(Palette.ink)
                    .padding(.top, 2)
                Text("没有广告，只有问题和回答。")
                    .font(Typo.sans(13.5))
                    .lineSpacing(4)
                    .foregroundStyle(Palette.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)

            VStack(spacing: 10) {
                Button {
                    showWebLogin = true
                } label: {
                    Text("用知乎账号登录")
                        .font(Typo.sans(15, weight: .semibold))
                        .foregroundStyle(Palette.onBlue)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Palette.blue, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    showCookieSheet = true
                } label: {
                    Text("手动填写 Cookie")
                        .font(Typo.sans(15))
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Palette.outline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    session.continueAsGuest()
                } label: {
                    Text("先不登录，随便看看")
                        .font(Typo.sans(13))
                        .foregroundStyle(Palette.ink)
                        .underline(true, color: Palette.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                }
                .buttonStyle(.plain)
                .padding(.top, 2)

                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "lock")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.top, 3)
                        .accessibilityHidden(true)
                    Text("知乎官方页面登录 · 只存在本机钥匙串")
                        .font(Typo.sans(11))
                        .lineSpacing(3)
                }
                .foregroundStyle(Palette.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 6)
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
        .frame(maxWidth: isPad ? 440 : .infinity, maxHeight: isPad ? 620 : .infinity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background.ignoresSafeArea())
        .sheet(isPresented: $showWebLogin) {
            LoginWebSheet()
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: $showCookieSheet) {
            LoginCookieSheet()
        }
    }
}

#Preview {
    LoginView()
        .environment(ZhihuSession.shared)
}
