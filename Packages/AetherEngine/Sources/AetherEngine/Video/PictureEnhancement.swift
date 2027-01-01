import Foundation

// Added for Thor.

/// How much the upscale stage cleans and sharpens a picture before it scales it
/// (`AetherEngine.setPictureEnhancement`). Each level is less GPU work than the one above it, so a device
/// that can't keep up goes down one at a time.
public enum PictureEnhancement: Int, Sendable, Equatable {
    /// The scaler alone.
    case off
    /// Sharpening alone.
    case light
    /// Noise and compression damage are smoothed first.
    case balanced
    /// The same over a wider area, with more sharpening.
    case strong

    /// One level down. `.off` stays.
    var lower: PictureEnhancement { PictureEnhancement(rawValue: rawValue - 1) ?? .off }
}

/// What one level does, in 8-bit codes wherever it is about brightness. The values were picked on soft, JPEG
/// compressed stills and on noisy still and panning sequences, not on an Apple TV.
struct PictureEnhancementRecipe: Equatable, Sendable {
    /// Neighbours further off than this don't count as the same surface. 0 leaves the cleaning out.
    var noise: Float = 0
    /// How much of the cleaned value is taken.
    var spatial: Float = 0
    /// Also four neighbours two samples away, which reach across the edge of a small compression block.
    var wide = false
    /// How much of the frame before is taken where nothing moves.
    var temporal: Float = 0
    /// From this much change on average the picture counts as moving a little, and from `moving` entirely.
    var still: Float = 1.5
    var moving: Float = 4
    /// Detail of one sample, and of two: a picture that was stretched before it was sent has none of the first.
    var fine: Float
    var broad: Float
    /// Spots with less contrast than about this are noise, and aren't sharpened.
    var floor: Float
    /// How far past its neighbours a sample may go, as a share of their contrast: 0 draws no halo at all.
    var overshoot: Float

    /// Nil for `.off`. After VideoToolbox's super resolution, which sharpens by itself, half the sharpening.
    static func of(_ level: PictureEnhancement, afterML: Bool) -> PictureEnhancementRecipe? {
        var recipe: PictureEnhancementRecipe
        switch level {
        case .off:
            return nil
        case .light:
            recipe = PictureEnhancementRecipe(fine: 0.5, broad: 0.15, floor: 7, overshoot: 0)
        case .balanced:
            recipe = PictureEnhancementRecipe(noise: 6, spatial: 0.8, temporal: 0.35,
                                              fine: 0.8, broad: 0.35, floor: 5, overshoot: 0.02)
        case .strong:
            recipe = PictureEnhancementRecipe(noise: 9, spatial: 1, wide: true, temporal: 0.5, still: 2, moving: 5,
                                              fine: 1.3, broad: 0.7, floor: 4, overshoot: 0.04)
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
