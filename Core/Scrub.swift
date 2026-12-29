import Foundation

/// How far a swipe on the remote moves through a recording.
enum Scrub {
    /// Seconds for a stretch of a swipe, given in points, at a speed in points per second. The pad is about 1,900 wide.
    /// A slow finger goes through a minute and a half and a flick through ten, so both a missed play and a missed quarter are close.
    static func seconds(moved: Double, speed: Double) -> Double {
        moved / 1900 * 90 * (1 + min(9, pow(abs(speed) / 2600, 1.6)))
    }

    /// The same for a movie or an episode, which has an end. A slow finger goes through a minute, a flick through a third of it,
    /// so a long film doesn't take more swipes than a short one.
    static func seconds(moved: Double, speed: Double, of length: Double) -> Double {
        let slow = 60.0, fast = max(slow, length / 3)
        let push = min(1, max(0, (abs(speed) - 700) / 5000))
        return moved / 1900 * (slow + (fast - slow) * pow(push, 1.5))
    }

    /// "+12:40" or "−00:30": how far the aim is from the picture.
    static func delta(_ seconds: Int) -> String { (seconds < 0 ? "−" : "+") + Clock.text(abs(seconds)) }
}
