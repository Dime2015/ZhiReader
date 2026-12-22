import XCTest
@testable import ZhiReader

final class UXPassErrorTextTests: XCTestCase {
    func testURLErrorMessages() {
        XCTAssertEqual(URLError(.notConnectedToInternet).userMessage, "当前没有网络连接")
        XCTAssertEqual(URLError(.networkConnectionLost).userMessage, "当前没有网络连接")
        XCTAssertEqual(URLError(.dataNotAllowed).userMessage, "当前没有网络连接")
        XCTAssertEqual(URLError(.timedOut).userMessage, "请求超时，请稍后重试")
        XCTAssertEqual(URLError(.cannotFindHost).userMessage, "连接不上知乎，请检查网络")
        XCTAssertEqual(URLError(.cannotConnectToHost).userMessage, "连接不上知乎，请检查网络")
        XCTAssertEqual(URLError(.dnsLookupFailed).userMessage, "连接不上知乎，请检查网络")
        XCTAssertEqual(URLError(.secureConnectionFailed).userMessage, "连接不上知乎，请检查网络")
        XCTAssertEqual(URLError(.cancelled).userMessage, "")
        XCTAssertEqual(CancellationError().userMessage, "")
    }

    func testNSErrorInURLDomainIsMapped() {
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
        XCTAssertEqual(error.userMessage, "请求超时，请稍后重试")
    }

    func testZhihuErrorMessages() {
        XCTAssertEqual(ZhihuError.notLoggedIn.userMessage, "登录已失效，请重新登录")
        XCTAssertEqual(ZhihuError.riskControl.userMessage, ZhihuError.riskControl.errorDescription)
        XCTAssertEqual(ZhihuError.http(400, "这条内容已被删除").userMessage, "这条内容已被删除")
        XCTAssertEqual(ZhihuError.http(502, "").userMessage, "知乎暂时无法访问（错误 502）")
        XCTAssertEqual(ZhihuError.http(503, "Service Unavailable").userMessage, "知乎暂时无法访问（错误 503）")
        XCTAssertEqual(ZhihuError.http(403, "").userMessage, "没有权限查看（错误 403）")
        XCTAssertEqual(ZhihuError.http(404, "Not Found").userMessage, "内容不存在或已删除")
        XCTAssertEqual(ZhihuError.http(429, "").userMessage, "请求失败（429）")
        XCTAssertEqual(ZhihuError.decoding("回答").userMessage, "数据格式有变化，暂时无法显示")
        XCTAssertEqual(ZhihuError.decoding("响应不是有效的 JSON").userMessage, "数据格式有变化，暂时无法显示")
        // Complete sentences written for the user are kept.
        XCTAssertEqual(ZhihuError.decoding("评论不能为空").userMessage, "评论不能为空")
    }

    func testOtherErrorsFallBackToLocalizedDescription() {
        struct Custom: LocalizedError { var errorDescription: String? { "自定义错误" } }
        XCTAssertEqual(Custom().userMessage, "自定义错误")
    }

    func testNeedsLogin() {
        XCTAssertTrue(ZhihuError.notLoggedIn.needsLogin)
        XCTAssertTrue(ZhihuError.riskControl.needsLogin)
        XCTAssertFalse(ZhihuError.http(401, "").needsLogin)
        XCTAssertFalse(ZhihuError.decoding("x").needsLogin)
        XCTAssertFalse(URLError(.notConnectedToInternet).needsLogin)
    }

    @MainActor
    func testErrorStateOffersReloginWhenNeeded() {
        var retried = false
        let login = ErrorState(error: ZhihuError.notLoggedIn) { retried = true }
        XCTAssertEqual(login.title, "登录已失效")
        XCTAssertEqual(login.actionTitle, "重新登录")
        XCTAssertTrue(login.needsLogin)

        let offline = ErrorState(error: URLError(.notConnectedToInternet), title: "评论加载失败") { retried = true }
        XCTAssertEqual(offline.title, "评论加载失败")
        XCTAssertEqual(offline.message, "当前没有网络连接")
        XCTAssertEqual(offline.actionTitle, "重试")
        offline.action()
        XCTAssertTrue(retried)
    }

    func testCompactUsesCountFormat() {
        for n in [0, 7, 999, 2300, 9999, 10_000, 21_000, 12_345, 230_000_000, -3402] {
            XCTAssertEqual(n.compact, CountFormat.string(n))
        }
        XCTAssertEqual(2300.compact, "2,300")
        XCTAssertEqual(21_000.compact, "2.1 万")
        XCTAssertFalse(12_345.compact.contains("k"))
        XCTAssertFalse("\(12_345.compact) 人关注".contains("  "))
    }
}

@MainActor
final class UXPassToastCenterTests: XCTestCase {
    private func makeCenter(plain: Duration = .seconds(60), undo: Duration = .seconds(60)) -> ToastCenter {
        ToastCenter(plainDuration: plain, undoDuration: undo, feedback: false)
    }

    func testShowSetsCurrent() {
        let center = makeCenter()
        center.show("已复制链接", style: .success)
        XCTAssertEqual(center.current?.message, "已复制链接")
        XCTAssertEqual(center.current?.style, .success)
        XCTAssertNil(center.current?.undoTitle)
    }

    func testEmptyMessageShowsNothing() {
        let center = makeCenter()
        center.show("   ")
        XCTAssertNil(center.current)
        center.show(CancellationError().userMessage, style: .error)
        XCTAssertNil(center.current)
    }

    func testNewToastReplacesCurrent() {
        let center = makeCenter()
        center.show("第一条")
        let first = center.current?.id
        center.show("第二条", style: .error)
        XCTAssertEqual(center.current?.message, "第二条")
        XCTAssertNotEqual(center.current?.id, first)
    }

    func testUndoRunsOnceAndDismisses() {
        let center = makeCenter()
        var undone = 0
        center.show("已移除", undo: { undone += 1 })
        XCTAssertEqual(center.current?.undoTitle, "撤销")
        center.performUndo()
        XCTAssertNil(center.current)
        center.performUndo()
        XCTAssertEqual(undone, 1)
    }

    func testReplacedToastDropsItsUndo() {
        let center = makeCenter()
        var undone = false
        center.show("已移除", undoTitle: "恢复", undo: { undone = true })
        XCTAssertEqual(center.current?.undoTitle, "恢复")
        center.show("已复制链接")
        center.performUndo()
        XCTAssertFalse(undone)
    }

    func testAutoDismissAfterDuration() async {
        let center = makeCenter(plain: .milliseconds(20))
        center.show("短暂")
        XCTAssertNotNil(center.current)
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(center.current)
    }

    func testReplacingCancelsPreviousTimer() async {
        let center = makeCenter(plain: .milliseconds(30), undo: .seconds(60))
        center.show("会被替换")
        center.show("带撤销", undo: {})
        try? await Task.sleep(for: .milliseconds(200))
        // The first toast's timer must not hide the second one.
        XCTAssertEqual(center.current?.message, "带撤销")
        center.dismiss()
        XCTAssertNil(center.current)
    }
}
