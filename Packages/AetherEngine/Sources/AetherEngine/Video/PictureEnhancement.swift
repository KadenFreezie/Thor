import Foundation

// Added for Thor.

/// How much the upscale stage cleans and sharpens a picture before it scales it
/// (`AetherEngine.setPictureEnhancement`). Each level is less GPU work than the one above it, so a device
/// that can't keep up goes down one at a time. Reads for each sample of brightness, which is most of the cost: about
/// 45 for `.light`, 50 for `.balanced` and 65 for `.strong`, next to 7 to 12 a sample on the screen for Lanczos. The
/// half-size color plane adds a sixth. None of it was timed on an Apple TV, which is what the overrun check is for.
public enum PictureEnhancement: Int, Sendable, Equatable {
    /// The scaler alone.
    case off
    /// A little less grain, and sharper edges.
    case light
    /// Much less grain and compression damage, for a grainy sports channel.
    case balanced
    /// The same over a wider area, with more sharpening.
    case strong

    /// One level down. `.off` stays.
    var lower: PictureEnhancement { PictureEnhancement(rawValue: rawValue - 1) ?? .off }
}

/// What one level does, in 8-bit codes wherever it is about brightness. How much counts as grain is measured on the
/// picture (`PictureEnhancer`), and everything that cleans goes by it. The values were picked on made-up pictures
/// with grain, compression blocks and movement, not on an Apple TV.
struct PictureEnhancementRecipe: Equatable, Sendable {
    /// How much of what the neighbours say is taken, and how far off they may be, counted in grain.
    var spatial: Float
    var reach: Float
    /// The neighbours within this distance, squared: 2 is the 8 next to a sample, 4 is 12 of them and 8 is 24.
    var around: Int32
    /// How much of the frame before is taken where nothing moves.
    var temporal: Float
    /// The grain that is reckoned with at the very least, for what a picture hides, and at most.
    var least: Float
    var most: Float
    /// Ripples beside an edge, as a share of its contrast.
    var ringing: Float
    /// The largest step between two compression blocks that is evened out.
    var block: Float
    /// Detail of one sample, and of two: a picture that was stretched before it was sent has none of the first.
    var fine: Float
    var broad: Float
    /// Spots with less contrast than about this aren't sharpened, nor those that don't stand out from this many times the grain.
    var floor: Float
    var aboveGrain: Float
    /// How far past its neighbours a sample may go, as a share of their contrast: 0 draws no halo at all.
    var overshoot: Float

    /// Nil for `.off`. After VideoToolbox's super resolution, which sharpens by itself, half the sharpening.
    static func of(_ level: PictureEnhancement, afterML: Bool) -> PictureEnhancementRecipe? {
        var recipe: PictureEnhancementRecipe
        switch level {
        case .off:
            return nil
        case .light:
            recipe = PictureEnhancementRecipe(spatial: 0.6, reach: 2.5, around: 2, temporal: 0.5, least: 0.3, most: 8,
                                              ringing: 0.015, block: 5, fine: 0.5, broad: 0.15, floor: 7, aboveGrain: 2, overshoot: 0)
        case .balanced:
            recipe = PictureEnhancementRecipe(spatial: 0.9, reach: 3, around: 4, temporal: 0.7, least: 0.6, most: 9,
                                              ringing: 0.025, block: 8, fine: 0.8, broad: 0.35, floor: 5, aboveGrain: 2, overshoot: 0.02)
        case .strong:
            recipe = PictureEnhancementRecipe(spatial: 1, reach: 3.5, around: 8, temporal: 0.8, least: 1, most: 12,
                                              ringing: 0.03, block: 12, fine: 1.1, broad: 0.6, floor: 4, aboveGrain: 2, overshoot: 0.02)
        }
        if afterML {
            recipe.fine /= 2
            recipe.broad /= 2
        }
        return recipe
    }
}

extension AetherEngine {
    /// Sets how the upscale stage treats the picture, for the session that plays and every later one. It takes
    /// effect within a few frames and never reloads. It does nothing for a session that isn't upscaled: that
    /// is `LoadOptions.upscalesLowResolutionVideo` and `upscalesFullHDVideo`, decided by `load`.
    ///
    /// `bypassed` passes every frame through as it was decoded, with the stage kept ready: for a host that
    /// shows the picture small, and for comparing with and without. `again` also forgets what was too slow on
    /// this device earlier: for a viewer who asks for it by hand.
    public func setPictureEnhancement(_ level: PictureEnhancement, bypassed: Bool = false, again: Bool = false) {
        if again { UpscaleCostMemories.forget() }
        pictureEnhancement = level
        upscaleBypassed = bypassed
        #if !targetEnvironment(simulator)
        if #available(tvOS 26, iOS 26, macOS 26, visionOS 26, *),
           let upscaler = softwareHost?.frameUpscaler as? FrameUpscaler {
            upscaler.setEnhancement(level, bypassed: bypassed, again: again)
        }
        #endif
    }

    /// What the upscale stage runs right now, which can be less than what was asked for where the device
    /// can't keep up. Nil while no frame is upscaled.
    public var runningPictureEnhancement: PictureEnhancement? {
        #if targetEnvironment(simulator)
        return nil
        #else
        guard #available(tvOS 26, iOS 26, macOS 26, visionOS 26, *),
              let upscaler = softwareHost?.frameUpscaler as? FrameUpscaler else { return nil }
        return upscaler.runningEnhancement
        #endif
    }
}

/// Levels that were too slow, seen in this process: a later stage at least as large and as fast starts below
/// them. Counted like `LineArtCostMemory`, so only what happened twice is remembered.
enum EnhancementCostMemory {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var overruns: [LineArtCostMemory.Overrun] = []

    static func record(_ level: PictureEnhancement, plan: UpscalePlan, frameInterval: Double, meanMs: Double) {
        lock.lock(); defer { lock.unlock() }
        LineArtCostMemory.record(LineArtCostMemory.Overrun(width: plan.sourceWidth, height: plan.sourceHeight,
                                                           frameInterval: frameInterval, meanMs: meanMs,
                                                           work: level.rawValue), into: &overruns)
    }

    /// `level`, or the first one below it that isn't known to be too slow.
    static func start(_ level: PictureEnhancement, plan: UpscalePlan, frameInterval: Double) -> PictureEnhancement {
        lock.lock(); defer { lock.unlock() }
        var level = level
        while level != .off, LineArtCostMemory.remembered(in: overruns, pixels: plan.sourceWidth * plan.sourceHeight,
                                                          frameInterval: frameInterval, work: level.rawValue) != nil {
            level = level.lower
        }
        return level
    }

    static func reset() {
        lock.lock(); overruns.removeAll(); lock.unlock()
    }
}
