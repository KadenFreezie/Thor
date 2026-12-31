import UIKit
#if os(tvOS)
import TVVLCKit
#else
import MobileVLCKit
#endif

/// Lets go of a VLC player without freezing or crashing the app.
///
/// Freeing a player waits until VLC has closed its stream. VLC, while it is still opening a picture, waits for the
/// main thread and then draws in the view it was given. So the player is freed away from the main thread,
/// and its view only after that. Whoever owns a VLCMediaPlayer calls this in its deinit.
enum VLCDisposal {
    private final class Last: @unchecked Sendable {
        var vlc: VLCMediaPlayer?
        var surface: UIView?
        init(_ vlc: VLCMediaPlayer, _ surface: UIView) { self.vlc = vlc; self.surface = surface }
    }

    static func free(_ vlc: VLCMediaPlayer, drawingIn surface: UIView) {
        vlc.stop()
        let last = Last(vlc, surface)
        // The wait lets the owner finish going away. Until then it still holds the player too.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 1) {
            autoreleasepool {
                last.vlc?.drawable = nil
                last.vlc = nil
            }
            DispatchQueue.main.async { last.surface = nil }
        }
    }
}
