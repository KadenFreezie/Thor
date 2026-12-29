import AVFoundation
import os

/// Lets VLC mix a film down to stereo by itself.
///
/// VLC sends 7.1 to a soundbar that takes 5.1 as it is, and nothing is heard. It mixes down only where the Apple TV says it has two
/// channels, and has no setting for it. So while VLC plays a film, two is what it is told. Everything else gets the true number.
enum StereoSound {
    private static let on = OSAllocatedUnfairLock(initialState: false)

    static func use(_ wanted: Bool) {
        if wanted { _ = installed }
        on.withLock { $0 = wanted }
    }

    private static let installed: Bool = {
        let question = #selector(getter: AVAudioSession.maximumOutputNumberOfChannels)
        guard let method = class_getInstanceMethod(AVAudioSession.self, question) else { return false }
        typealias Answer = @convention(c) (AnyObject, Selector) -> Int
        let original = unsafeBitCast(method_getImplementation(method), to: Answer.self)
        let answer: @convention(block) (AnyObject) -> Int = { session in
            let real = original(session, question)
            return on.withLock { $0 } ? min(2, real) : real
        }
        method_setImplementation(method, imp_implementationWithBlock(answer))
        return true
    }()
}
