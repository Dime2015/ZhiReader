import SwiftUI
import UIKit
import XCTest
@testable import ZhiReader

final class LayoutMetricsTests: XCTestCase {
    func testIPhoneAlwaysResolvesCompactRegardlessOfWidth() {
        XCTAssertEqual(LayoutMetrics.resolve(width: 393, isPadIdiom: false).mode, .compact)
        XCTAssertEqual(LayoutMetrics.resolve(width: 1200, isPadIdiom: false).mode, .compact)
    }

    func testIPadWidthBreakpoints() {
        XCTAssertEqual(LayoutMetrics.resolve(width: 320, isPadIdiom: true).mode, .compact)
        XCTAssertEqual(LayoutMetrics.resolve(width: 574, isPadIdiom: true).mode, .compact)
        XCTAssertEqual(LayoutMetrics.resolve(width: 599, isPadIdiom: true).mode, .compact)

        XCTAssertEqual(LayoutMetrics.resolve(width: 600, isPadIdiom: true).mode, .mediumPortrait)
        XCTAssertEqual(LayoutMetrics.resolve(width: 756, isPadIdiom: true).mode, .mediumPortrait)
        XCTAssertEqual(LayoutMetrics.resolve(width: 959, isPadIdiom: true).mode, .mediumPortrait)

        XCTAssertEqual(LayoutMetrics.resolve(width: 960, isPadIdiom: true).mode, .wideLandscape)
        XCTAssertEqual(LayoutMetrics.resolve(width: 1158, isPadIdiom: true).mode, .wideLandscape)
    }

    func testReadingMaxWidthsByModeAndStage() {
        let compact = LayoutMetrics.resolve(width: 574, isPadIdiom: true)
        XCTAssertNil(compact.readingMaxWidth(stage: .browseAndRead, preference: .standard))

        let portrait = LayoutMetrics.resolve(width: 756, isPadIdiom: true)
        XCTAssertEqual(portrait.readingMaxWidth(stage: .browseAndRead, preference: .standard), 620)
        XCTAssertEqual(portrait.readingMaxWidth(stage: .focusRead, preference: .wide), 620)

        let landscape = LayoutMetrics.resolve(width: 1158, isPadIdiom: true)
        XCTAssertEqual(landscape.readingMaxWidth(stage: .browseAndRead, preference: .standard), 600)
        XCTAssertEqual(landscape.readingMaxWidth(stage: .browseAndRead, preference: .wide), 680)
        XCTAssertEqual(landscape.readingMaxWidth(stage: .readAndComments, preference: .standard), 580)
        XCTAssertEqual(landscape.readingMaxWidth(stage: .readAndComments, preference: .wide), 640)
        XCTAssertEqual(landscape.readingMaxWidth(stage: .focusRead, preference: .standard), 640)
        XCTAssertEqual(landscape.readingMaxWidth(stage: .focusRead, preference: .wide), 720)
    }

    @MainActor
    func testPadStageCoordinatorTransitions() {
        let coordinator = PadStageCoordinator(initialTab: .home)
        XCTAssertEqual(coordinator.activeTab, .home)
        XCTAssertEqual(coordinator.stageMode, .browseAndRead)

        coordinator.openDetail(.answer(id: "a1"))
        XCTAssertEqual(coordinator.currentDetailRoot, .answer(id: "a1"))
        XCTAssertTrue(coordinator.isDetailAtRoot)

        let ref = ContentRef(kind: .answer, id: "a1")
        coordinator.toggleComments(for: ref, totalCount: 120) {}
        XCTAssertEqual(coordinator.stageMode, .readAndComments)
        XCTAssertEqual(coordinator.commentsSession?.ref, ref)

        // Tapping sidebar toggle from comments exits comments back to browse+read.
        coordinator.toggleFocusOrSidebar()
        XCTAssertEqual(coordinator.stageMode, .browseAndRead)
        XCTAssertNil(coordinator.commentsSession)

        // Tapping sidebar toggle from browse+read enters focusRead, and again returns.
        coordinator.toggleFocusOrSidebar()
        XCTAssertEqual(coordinator.stageMode, .focusRead)
        coordinator.toggleFocusOrSidebar()
        XCTAssertEqual(coordinator.stageMode, .browseAndRead)

        // Opening another answer while comments are open closes stale comments.
        coordinator.toggleComments(for: ref, totalCount: 120) {}
        coordinator.openDetail(.answer(id: "a2"))
        XCTAssertEqual(coordinator.stageMode, .browseAndRead)
        XCTAssertNil(coordinator.commentsSession)
        XCTAssertEqual(coordinator.currentDetailRoot, .answer(id: "a2"))

        // Switching tabs resets stageMode to browseAndRead.
        coordinator.toggleFocusOrSidebar()
        XCTAssertEqual(coordinator.stageMode, .focusRead)
        coordinator.selectTab(.collections)
        XCTAssertEqual(coordinator.activeTab, .collections)
        XCTAssertEqual(coordinator.stageMode, .browseAndRead)

        // Next answer while comments stay open updates commentsSession.
        let refB = ContentRef(kind: .answer, id: "b1")
        coordinator.toggleComments(for: refB, totalCount: 10) {}
        let refB2 = ContentRef(kind: .answer, id: "b2")
        coordinator.syncReaderDocument(refB2, totalCount: 44) {}
        XCTAssertEqual(coordinator.commentsSession?.ref, refB2)
        XCTAssertEqual(coordinator.commentsSession?.totalCount, 44)
    }

    func testIPadLandscapeRailAndStageBudget() {
        XCTAssertEqual(LayoutMetrics.railWidth, 80)
        XCTAssertEqual(1158 - LayoutMetrics.railWidth - LayoutMetrics.homeListWidth, 702)
        XCTAssertEqual(1158 - LayoutMetrics.railWidth - LayoutMetrics.commentsPaneWidth, 678)
    }

    func testSwipeDismissShouldBegin() {
        // Clean rightward and mild diagonal right swipes begin.
        XCTAssertTrue(SwipeDismissDecision.shouldBegin(velocity: CGPoint(x: 400, y: 0), translation: CGPoint(x: 12, y: 0)))
        XCTAssertTrue(SwipeDismissDecision.shouldBegin(velocity: CGPoint(x: 400, y: 200), translation: CGPoint(x: 10, y: 4)))
        XCTAssertTrue(SwipeDismissDecision.shouldBegin(velocity: CGPoint(x: 400, y: -200), translation: CGPoint(x: 0, y: 0)))

        // Leftward, vertical, or negative translation are rejected.
        XCTAssertFalse(SwipeDismissDecision.shouldBegin(velocity: CGPoint(x: -400, y: 0), translation: CGPoint(x: -10, y: 0)))
        XCTAssertFalse(SwipeDismissDecision.shouldBegin(velocity: CGPoint(x: 0, y: 400), translation: CGPoint(x: 0, y: 10)))
        XCTAssertFalse(SwipeDismissDecision.shouldBegin(velocity: CGPoint(x: 200, y: 200), translation: CGPoint(x: 10, y: 10)))
        XCTAssertFalse(SwipeDismissDecision.shouldBegin(velocity: CGPoint(x: 400, y: 0), translation: CGPoint(x: -2, y: 0)))
    }

    func testSwipeDismissShouldCommitSheet() {
        // Mid-drag requires > 110.
        XCTAssertFalse(SwipeDismissDecision.shouldCommitSheet(translationX: 110, velocityX: 900, isEnded: false))
        XCTAssertTrue(SwipeDismissDecision.shouldCommitSheet(translationX: 111, velocityX: 100, isEnded: false))

        // On release: distance > 60 OR flick (vx > 650 && dx > 12).
        XCTAssertTrue(SwipeDismissDecision.shouldCommitSheet(translationX: 61, velocityX: 0, isEnded: true))
        XCTAssertFalse(SwipeDismissDecision.shouldCommitSheet(translationX: 60, velocityX: 400, isEnded: true))
        XCTAssertTrue(SwipeDismissDecision.shouldCommitSheet(translationX: 13, velocityX: 651, isEnded: true))
        XCTAssertFalse(SwipeDismissDecision.shouldCommitSheet(translationX: 12, velocityX: 900, isEnded: true))
    }

    func testSwipeDismissShouldCommitPane() {
        XCTAssertTrue(SwipeDismissDecision.shouldCommitPane(translationX: 81, velocityX: 0))
        XCTAssertFalse(SwipeDismissDecision.shouldCommitPane(translationX: 80, velocityX: 300))
        XCTAssertTrue(SwipeDismissDecision.shouldCommitPane(translationX: 17, velocityX: 601))
        XCTAssertFalse(SwipeDismissDecision.shouldCommitPane(translationX: 16, velocityX: 900))
        XCTAssertFalse(SwipeDismissDecision.shouldCommitPane(translationX: 40, velocityX: 200))
    }

    func testSwipeDismissInteractiveOffset() {
        XCTAssertEqual(SwipeDismissDecision.interactiveOffset(translationX: -24), 0)
        XCTAssertEqual(SwipeDismissDecision.interactiveOffset(translationX: 0), 0)
        XCTAssertEqual(SwipeDismissDecision.interactiveOffset(translationX: 48), 48)
    }

    @MainActor
    func testSwipeDismissHasPushedNavigation() {
        let rootVC = UIViewController()
        let nav = UINavigationController(rootViewController: rootVC)
        XCTAssertFalse(SwipeDismissDecision.hasPushedNavigation(in: nav))

        nav.pushViewController(UIViewController(), animated: false)
        XCTAssertTrue(SwipeDismissDecision.hasPushedNavigation(in: nav))

        let container = UIViewController()
        container.addChild(nav)
        nav.didMove(toParent: container)
        XCTAssertTrue(SwipeDismissDecision.hasPushedNavigation(in: container))

        nav.popToRootViewController(animated: false)
        XCTAssertFalse(SwipeDismissDecision.hasPushedNavigation(in: container))
    }

    @MainActor
    func testPadStageCoordinatorRestoreBrowseAndReadAndOverlayFlag() {
        let coordinator = PadStageCoordinator(initialTab: .home)
        XCTAssertFalse(coordinator.isDetailOverlayActive)

        let ref = ContentRef(kind: .answer, id: "a1")
        coordinator.toggleComments(for: ref, totalCount: 12) {}
        XCTAssertEqual(coordinator.stageMode, .readAndComments)
        XCTAssertNotNil(coordinator.commentsSession)

        coordinator.restoreBrowseAndRead()
        XCTAssertEqual(coordinator.stageMode, .browseAndRead)
        XCTAssertNil(coordinator.commentsSession)

        coordinator.toggleFocusOrSidebar()
        XCTAssertEqual(coordinator.stageMode, .focusRead)
        coordinator.restoreBrowseAndRead()
        XCTAssertEqual(coordinator.stageMode, .browseAndRead)
    }

    func testScrollAnchorStateTracksAndProtectsAgainstTransientNil() {
        var state = ScrollAnchorState()
        let protected: Set<String> = ["pin-1"]

        // Ignored before tracking starts.
        state.didObserveTop("row-5", isScrolling: true, protectedTopIDs: protected)
        XCTAssertNil(state.stableAnchor)
        XCTAssertFalse(state.dirty)

        // Tracks non-nil rows once active.
        state.isTracking = true
        state.didObserveTop("row-5", isScrolling: false, protectedTopIDs: protected)
        XCTAssertEqual(state.stableAnchor, "row-5")
        XCTAssertTrue(state.dirty)

        // Transient nil while idle does NOT erase the saved anchor.
        state.didObserveTop(nil, isScrolling: false, protectedTopIDs: protected)
        XCTAssertEqual(state.stableAnchor, "row-5")

        // Freeze during resize ignores transient mid-animation row churn.
        let frozen = state.beginResize(currentTopID: "row-1", protectedTopIDs: protected)
        XCTAssertEqual(frozen, "row-5")
        XCTAssertTrue(state.isResizing)
        state.didObserveTop("row-99", isScrolling: false, protectedTopIDs: protected)
        XCTAssertEqual(state.stableAnchor, "row-5")
        XCTAssertFalse(state.consumeDirtyAnchor().shouldSave)
        state.endResize()

        // Explicit scroll to top/protected ID or nil while scrolling clears anchor.
        state.didObserveTop(homeTopAnchor, isScrolling: false, protectedTopIDs: protected)
        XCTAssertNil(state.stableAnchor)
        var saved = state.consumeDirtyAnchor()
        XCTAssertTrue(saved.shouldSave)
        XCTAssertNil(saved.anchor)

        state.didObserveTop("row-7", isScrolling: true, protectedTopIDs: protected)
        saved = state.consumeDirtyAnchor()
        XCTAssertTrue(saved.shouldSave)
        XCTAssertEqual(saved.anchor, "row-7")
        XCTAssertFalse(state.consumeDirtyAnchor().shouldSave)

        state.didObserveTop("pin-1", isScrolling: false, protectedTopIDs: protected)
        XCTAssertNil(state.stableAnchor)

        state.didObserveTop("row-8", isScrolling: true, protectedTopIDs: protected)
        state.didObserveTop(nil, isScrolling: true, protectedTopIDs: protected)
        XCTAssertNil(state.stableAnchor)
    }

    func testRowVisibilityTrackerCurrentAnchor() {
        let tracker = RowVisibilityTracker()
        tracker.ids = ["r0", "r1", "r2", "r3"]
        tracker.clearsOnFirstItem = true

        tracker.appeared("r0")
        tracker.appeared("r1")
        XCTAssertNil(tracker.currentAnchor)

        tracker.disappeared("r0")
        XCTAssertEqual(tracker.currentAnchor, "r1")

        tracker.appeared("r2")
        tracker.disappeared("r1")
        XCTAssertEqual(tracker.currentAnchor, "r2")

        tracker.isTracking = true
        tracker.flush()
        XCTAssertEqual(tracker.currentAnchor, "r2")
    }

    @MainActor
    func testPadStageCoordinatorPreservesStateAcrossLayoutModeTransitions() {
        let coordinator = PadStageCoordinator(initialTab: .home)
        var masterPath = NavigationPath()
        masterPath.append(Route.question(id: "q1"))
        coordinator.setMasterPath(masterPath, for: .home)
        var portraitPath = NavigationPath()
        portraitPath.append(Route.answer(id: "a9"))
        coordinator.setPortraitPath(portraitPath, for: .home)
        coordinator.openDetail(.answer(id: "a1"), in: .home)
        coordinator.toggleComments(for: ContentRef(kind: .answer, id: "a1"), totalCount: 8) {}

        XCTAssertEqual(coordinator.stageMode, .readAndComments)
        coordinator.handleLayoutTransition(from: .wideLandscape, to: .mediumPortrait)
        XCTAssertEqual(coordinator.stageMode, .browseAndRead)
        XCTAssertNil(coordinator.commentsSession)
        XCTAssertEqual(coordinator.activeTab, .home)
        XCTAssertEqual(coordinator.detailRoots[.home], .answer(id: "a1"))
        XCTAssertEqual(coordinator.masterPath(for: .home).count, 1)
        XCTAssertEqual(coordinator.portraitPath(for: .home).count, 1)

        coordinator.handleLayoutTransition(from: .mediumPortrait, to: .wideLandscape)
        XCTAssertEqual(coordinator.stageMode, .browseAndRead)
        XCTAssertEqual(coordinator.activeTab, .home)
        XCTAssertEqual(coordinator.detailRoots[.home], .answer(id: "a1"))
        XCTAssertEqual(coordinator.masterPath(for: .home).count, 1)
        XCTAssertEqual(coordinator.portraitPath(for: .home).count, 1)
    }

    func testSwipeDismissLeftDecision() {
        XCTAssertTrue(SwipeDismissDecision.shouldBeginLeft(velocity: CGPoint(x: -420, y: 0), translation: CGPoint(x: -12, y: 0)))
        XCTAssertTrue(SwipeDismissDecision.shouldBeginLeft(velocity: CGPoint(x: -420, y: 200), translation: CGPoint(x: -8, y: 4)))
        XCTAssertTrue(SwipeDismissDecision.shouldBeginLeft(velocity: CGPoint(x: -420, y: -200), translation: CGPoint(x: 0, y: 0)))

        XCTAssertFalse(SwipeDismissDecision.shouldBeginLeft(velocity: CGPoint(x: 400, y: 0), translation: CGPoint(x: 10, y: 0)))
        XCTAssertFalse(SwipeDismissDecision.shouldBeginLeft(velocity: CGPoint(x: 0, y: -400), translation: CGPoint(x: 0, y: -10)))
        XCTAssertFalse(SwipeDismissDecision.shouldBeginLeft(velocity: CGPoint(x: -200, y: 200), translation: CGPoint(x: -10, y: 10)))
        XCTAssertFalse(SwipeDismissDecision.shouldBeginLeft(velocity: CGPoint(x: -400, y: 0), translation: CGPoint(x: 2, y: 0)))

        XCTAssertTrue(SwipeDismissDecision.shouldCommitLeft(translationX: -73, velocityX: 0))
        XCTAssertFalse(SwipeDismissDecision.shouldCommitLeft(translationX: -72, velocityX: -200))
        XCTAssertTrue(SwipeDismissDecision.shouldCommitLeft(translationX: -17, velocityX: -581))
        XCTAssertFalse(SwipeDismissDecision.shouldCommitLeft(translationX: -16, velocityX: -900))
    }

    @MainActor
    func testPadStageCoordinatorDetailRootRightSwipePriority() {
        let coordinator = PadStageCoordinator(initialTab: .home)
        coordinator.openDetail(.answer(id: "a1"), in: .home)
        coordinator.recordLastDetailAnswer(id: "a1", questionID: "q42")

        // Priority 1a: closes comments before switching to question (even when pushed on detailPath).
        var pushedPath = NavigationPath()
        pushedPath.append(Route.answer(id: "a1"))
        coordinator.setDetailPath(pushedPath, for: .home)
        coordinator.toggleComments(for: ContentRef(kind: .answer, id: "a1"), totalCount: 10) {}
        XCTAssertEqual(coordinator.stageMode, .readAndComments)
        XCTAssertTrue(coordinator.handleDetailRightSwipe())
        XCTAssertEqual(coordinator.stageMode, .browseAndRead)
        XCTAssertEqual(coordinator.masterPath(for: .home).count, 0)
        XCTAssertEqual(coordinator.detailRoots[.home], .answer(id: "a1"))

        // Back at root for focus-mode & parent-question tests.
        coordinator.setDetailPath(NavigationPath(), for: .home)
        coordinator.recordLastDetailAnswer(id: "a1", questionID: "q42")

        // Priority 1b: exits focus mode before switching to question.
        coordinator.toggleFocusOrSidebar()
        XCTAssertEqual(coordinator.stageMode, .focusRead)
        XCTAssertTrue(coordinator.handleDetailRightSwipe())
        XCTAssertEqual(coordinator.stageMode, .browseAndRead)
        XCTAssertEqual(coordinator.detailRoots[.home], .answer(id: "a1"))
        XCTAssertEqual(coordinator.masterPath(for: .home).count, 0)

        // Priority 2: switches RIGHT pane root to Question Q with revealParent, leaving left feed untouched.
        XCTAssertTrue(coordinator.canOpenQuestionInDetail)
        XCTAssertTrue(coordinator.handleDetailRightSwipe())
        XCTAssertEqual(coordinator.detailRoots[.home], .question(id: "q42"))
        XCTAssertEqual(coordinator.detailRootTransition, .revealParent)
        XCTAssertEqual(coordinator.masterPath(for: .home).count, 0)
        XCTAssertEqual(
            coordinator.returnAnswerByTab[.home],
            PadStageCoordinator.DetailQuestionReturn(questionID: "q42", answerRoute: .answer(id: "a1"))
        )

        // On Question Q: right-swipe no-ops; symmetric left-swipe re-pushes Answer A.
        XCTAssertFalse(coordinator.canOpenQuestionInDetail)
        XCTAssertFalse(coordinator.handleDetailRightSwipe())
        XCTAssertTrue(coordinator.canReturnToAnswerFromDetailQuestion)
        XCTAssertTrue(coordinator.handleDetailQuestionLeftSwipe())
        XCTAssertEqual(coordinator.detailPath(for: .home).count, 1)

        // Viewing Answer B updates return target; popping back and left-swiping pushes Answer B.
        coordinator.recordLastDetailAnswer(id: "a2", questionID: "q42")
        coordinator.setDetailPath(NavigationPath(), for: .home)
        XCTAssertEqual(
            coordinator.returnAnswerByTab[.home],
            PadStageCoordinator.DetailQuestionReturn(questionID: "q42", answerRoute: .answer(id: "a2"))
        )
        XCTAssertTrue(coordinator.handleDetailQuestionLeftSwipe())
        XCTAssertEqual(coordinator.detailPath(for: .home).count, 1)

        // Opening a new feed item resets transition to crossfade and clears return target.
        coordinator.openDetail(.article(id: "art1"), in: .home)
        XCTAssertEqual(coordinator.detailRootTransition, .crossfade)
        XCTAssertNil(coordinator.returnAnswerByTab[.home])
        XCTAssertFalse(coordinator.canOpenQuestionInDetail)
        XCTAssertFalse(coordinator.canReturnToAnswerFromDetailQuestion)
    }
}
