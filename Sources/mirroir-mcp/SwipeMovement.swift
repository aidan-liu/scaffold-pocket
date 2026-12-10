/*
 * Copyright 2026 Async-IO.org
 *
 * Licensed under the Apache License, Version 2.0 (the "License"); you may not
 * use this file except in compliance with the License. You may obtain a copy of
 * the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS, WITHOUT
 * WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the
 * License for the specific language governing permissions and limitations under
 * the License.
 */
// ABOUTME: Whether a swipe moved the screen: reads before and after, compared on the text in the scrolling band.
// ABOUTME: A swipe that moved nothing is sent once more; a second still swipe is reported, not called a success.

import Foundation
import HelperLib

/// What a swipe did to the screen, judged from settled reads taken before
/// and after it (pure transformation over the reads).
enum SwipeMovement: Equatable {
    /// The content in the band changed.
    case moved
    /// The band shows the same picture: the content is at its end, does not
    /// scroll that way, or the gesture was dropped.
    case still
    /// No comparison: a frame could not be captured or decoded.
    case unknown

    /// Share of changed pixels in the band at which the screen counts as
    /// moved. A scroll indicator flashing over still content changes well
    /// under 1%; a scroll of a few rows changes far more.
    static let movedShare: Double = 0.01

    /// Half the height of the band a horizontal swipe is judged on, as a
    /// fraction of the window height. A horizontal swipe moves one row (a
    /// carousel, a row of chips): judged on the whole screen, the static text
    /// above and below that row outweighs the row that moved.
    static let horizontalRowHalfHeight: Double = 0.1

    /// The band a swipe from (`fromX`, `fromY`) to (`toX`, `toY`) is judged on:
    /// for a mostly horizontal swipe, the row around its height within
    /// `content`; otherwise `content` itself.
    static func band(fromX: Double, fromY: Double, toX: Double, toY: Double,
                     windowHeight: Double, content: ClosedRange<Double>) -> ClosedRange<Double> {
        guard windowHeight > 0, isHorizontal(fromX: fromX, fromY: fromY, toX: toX, toY: toY) else { return content }
        let rowY = (fromY + toY) / 2 / windowHeight
        let low = max(content.lowerBound, rowY - horizontalRowHalfHeight)
        let high = min(content.upperBound, rowY + horizontalRowHalfHeight)
        return low < high ? low ... high : content
    }

    /// Whether a swipe from (`fromX`, `fromY`) to (`toX`, `toY`) is mostly horizontal.
    static func isHorizontal(fromX: Double, fromY: Double, toX: Double, toY: Double) -> Bool {
        abs(toX - fromX) > abs(toY - fromY)
    }

    /// Judged on the text in the band when either read has some: the text in
    /// place means still, even while the pixels change (an autoplaying card, a
    /// video, an animated banner). With no text at all, on the pixels.
    static func judge(before: ScreenDescriber.DescribeResult?, after: ScreenDescriber.DescribeResult?,
                      band: ClosedRange<Double>, windowHeight: Double) -> SwipeMovement {
        guard let before, let after, before.ocrFailure == nil, after.ocrFailure == nil else { return .unknown }
        let old = ScrollSeeker.contentTexts(before.elements, windowHeight: windowHeight, band: band)
        let new = ScrollSeeker.contentTexts(after.elements, windowHeight: windowHeight, band: band)
        if !old.isEmpty || !new.isEmpty {
            let share = ScrollSeeker.shareInPlace(old, new, tolerance: EnvConfig.scrollUnchangedPositionTolerance)
            return share >= EnvConfig.scrollUnchangedTextShare ? .still : .moved
        }
        return judge(before: Data(base64Encoded: before.screenshotBase64),
                     after: Data(base64Encoded: after.screenshotBase64), band: band)
    }

    static func judge(before: Data?, after: Data?, band: ClosedRange<Double>) -> SwipeMovement {
        guard let before, let after,
              let share = FrameFingerprint.changedShare(before, after, band: band) else { return .unknown }
        return share >= movedShare ? .moved : .still
    }
}

extension MirroirMCP {

    /// Send `swipe` and check that it moved the screen. A swipe that moved
    /// nothing is sent once more, since a gesture can be dropped; when that
    /// one moves nothing either, the reply says so instead of plain success.
    /// Returns the reply, or the swipe's own error.
    static func swipeCheckingMovement(
        ctx: TargetContext, from: (x: Double, y: Double), to: (x: Double, y: Double),
        reply: String, swipe: () -> String?
    ) -> MCPToolResult {
        let height = Double(ctx.bridge.getWindowInfo()?.size.height ?? 0)
        let band = SwipeMovement.band(
            fromX: from.x, fromY: from.y, toX: to.x, toY: to.y, windowHeight: height,
            content: ScrollSeeker.band(for: ctx.profile, orientation: ctx.bridge.getOrientation()))
        let horizontal = SwipeMovement.isHorizontal(fromX: from.x, fromY: from.y, toX: to.x, toY: to.y)
        let read = { ctx.ocrDescriber.describe(settleTimeoutUs: EnvConfig.frameSettleTimeoutUs) }
        let judge = { SwipeMovement.judge(before: $0, after: $1, band: band, windowHeight: height) }
        let before = height > 0 ? read() : nil
        if let error = swipe() { return .error(error) }
        var after = before == nil ? nil : read()
        let first = judge(before, after)
        guard first == .still else { return .text(reply) }
        DebugLog.log("swipe", "the screen did not move; sending the swipe once more")
        if let error = swipe() { return .error(error) }
        after = read()
        switch judge(before, after) {
        case .moved:
            return .text(reply + " (the first swipe moved nothing and was sent again; the second moved the screen)")
        case .still:
            let still = reply + ", but the screen did not move, also after a second swipe: the content is at "
                + "its end, does not scroll that way, or the gesture is not reaching it"
            guard horizontal else { return .text(still) }
            DebugLog.log("swipe", "horizontal swipe moved nothing twice")
            return .text(still + ". A horizontal row that ignores swipes may move with drag over the same "
                + "points; a drag across a list row can trigger that row's swipe actions")
        case .unknown:
            return .text(reply + " (the first swipe moved nothing and was sent again)")
        }
    }
}
