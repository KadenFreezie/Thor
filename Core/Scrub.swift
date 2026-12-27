import Foundation

/// How far a swipe on the remote moves through a recording.
enum Scrub {
    /// Seconds for a stretch of a swipe, given in points, at a speed in points per second. The pad is about 1,900 wide.
    /// A slow finger goes through a minute and a half and a flick through ten, so both a missed play and a missed quarter are close.
    static func seconds(moved: Double, speed: Double) -> Double {
        moved / 1900 * 90 * (1 + min(9, pow(abs(speed) / 2600, 1.6)))
    }
}
