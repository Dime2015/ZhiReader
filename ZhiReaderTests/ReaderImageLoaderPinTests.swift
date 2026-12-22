import XCTest
import UIKit
@testable import ZhiReader

final class ReaderImageLoaderPinTests: XCTestCase {
    private func solidImage(_ side: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
    }

    func testAnimationCostCountsDistinctFramesOnce() {
        let a = solidImage(10)
        let b = solidImage(10)
        // Repeats for frame timing reuse the same image, so they add nothing.
        XCTAssertEqual(ReaderImageLoader.memoryCost(frames: [a, a, a, b, b]), 2 * 10 * 10 * 4)
        XCTAssertEqual(ReaderImageLoader.memoryCost(frames: [a]), 10 * 10 * 4)
        XCTAssertEqual(ReaderImageLoader.memoryCost(frames: []), 0)
    }

    func testDecodedSideIsSameWhenLimitDoesNotBite() {
        // An 800×600 picture decodes to 800 px at both the inline and the viewer limit.
        XCTAssertEqual(ReaderImageLoader.decodedSide(width: 800, height: 600, maxPixel: 1600), 800)
        XCTAssertEqual(ReaderImageLoader.decodedSide(width: 800, height: 600, maxPixel: 3072), 800)
        // A big landscape picture is limited by each cap.
        XCTAssertEqual(ReaderImageLoader.decodedSide(width: 6000, height: 4000, maxPixel: 1600), 1600)
        XCTAssertEqual(ReaderImageLoader.decodedSide(width: 6000, height: 4000, maxPixel: 3072), 3072)
        // A tall screenshot keeps its height.
        XCTAssertEqual(ReaderImageLoader.decodedSide(width: 1000, height: 8000, maxPixel: 1600), 8000)
    }

    func testPinVotedAndFollowingFromRelation() {
        let voted = ZhihuMapper.pin(JSONValue(jsonString: #"{"id":"1","like_count":5,"comment_count":0,"content":[],"author":{"id":"a","url_token":"t","name":"n","is_following":true},"reaction":{"relation":{"vote":"Up","is_author":false}}}"#))
        XCTAssertTrue(voted.isVoted)
        XCTAssertTrue(voted.isFollowingAuthor)
        XCTAssertFalse(voted.isOwn)

        let viaVirtuals = ZhihuMapper.pin(JSONValue(jsonString: #"{"id":"2","self_create":true,"virtuals":{"is_liked":true},"content":[],"author":{"id":"a","url_token":"t","name":"n"}}"#))
        XCTAssertTrue(viaVirtuals.isVoted)
        XCTAssertFalse(viaVirtuals.isFollowingAuthor)
        XCTAssertTrue(viaVirtuals.isOwn)
    }

    func testPinDefaultsWhenFieldsAbsent() {
        let pin = ZhihuMapper.pin(JSONValue(jsonString: #"{"id":"3","content":[],"author":{"id":"a","url_token":"t","name":"n"},"reaction":{"relation":{"vote":"Neutral"}}}"#))
        XCTAssertFalse(pin.isVoted)
        XCTAssertFalse(pin.isFollowingAuthor)
        XCTAssertFalse(pin.isOwn)
        let sample = ZhihuMapper.pin(JSONValue(jsonString: Samples.pin))
        XCTAssertFalse(sample.isVoted)
        XCTAssertFalse(sample.isFollowingAuthor)
    }
}
