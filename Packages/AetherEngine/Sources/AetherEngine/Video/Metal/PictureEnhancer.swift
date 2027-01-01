#if !targetEnvironment(simulator)
import Foundation
import Metal

// Added for Thor.

/// Cleans and sharpens the planes of a 4:2:0 frame before `LanczosPlaneScaler` scales them, in the same
/// command buffer and compute encoder (`PictureEnhancement`).
///
/// It works at the size of the source, not of the screen. What a soft channel lacks is detail of one and two
/// source samples, which is out of a sharpener's reach once every sample is two or more wide, and 1080p is a
/// quarter of the work of 2160p. Nothing here goes through RGB: the planes are read and written as they are.
///
/// Two kernels:
/// - `enhanceClean` averages a sample with the neighbours that are close to it in brightness, and then, where
///   nothing moved, with the same place in the frame before. What moves is left to the frame it is in, so a
///   ball has no trail. Frames may come in decode order, which doesn't matter to a spot that stands still.
/// - `enhanceSharpen` adds detail back, most at medium contrast (as AMD's CAS does) and none to flat areas,
///   and keeps every sample within the range of its neighbours, so that lines and score graphics get no halo.
///
/// Interlaced channels were made whole before this, by the engine's deinterlacer on the decoder's side.
@available(tvOS 26, iOS 26, macOS 26, visionOS 26, *)
final class PictureEnhancer {

    /// What the scaler reads in place of the frame's own planes, and where the picture begins in each.
    struct Planes {
        var luma: MTLTexture
        var chroma: MTLTexture
        var lumaOrigin: (x: Int, y: Int)
        var chromaOrigin: (x: Int, y: Int)
    }

    /// Set before each frame is encoded.
    var level = PictureEnhancement.off

    private let width: Int
    private let height: Int
    private let afterML: Bool
    private let kernels: PictureEnhancerKernels
    private let io: MetalFrameIO
    /// Two of each, taken in turns. Up to two frames are on the GPU at once, and the cleaned one is also what
    /// the next frame looks back at. Metal keeps the order between command buffers of one queue.
    private let cleanLuma: [MTLTexture]
    private let cleanChroma: [MTLTexture]
    private let sharpLuma: [MTLTexture]
    private var turn = 0
    /// The other texture of `cleanLuma` holds the frame before this one.
    private var hasPast = false

    /// For a picture of `width` x `height`. `afterML` is for a picture VideoToolbox enlarged already.
    init(io: MetalFrameIO, width: Int, height: Int, afterML: Bool) throws {
        kernels = try PictureEnhancerKernels.shared(for: io.device)
        self.io = io
        self.width = width
        self.height = height
        self.afterML = afterML
        let device = io.device
        // 16 bits, so that what the cleaning gains between two codes reaches the scaler.
        func pair(_ width: Int, _ height: Int, _ format: MTLPixelFormat) throws -> [MTLTexture] {
            [try FrameChain.texture(device, width, height, format: format),
             try FrameChain.texture(device, width, height, format: format)]
        }
        cleanLuma = try pair(width, height, .r16Unorm)
        cleanChroma = try pair((width + 1) / 2, (height + 1) / 2, .rg16Unorm)
        sharpLuma = try pair(width, height, .r16Unorm)
    }

    /// Encodes the level's work for one frame and returns the planes to scale: the ones handed in where there
    /// is nothing to do. `origin` is where the picture begins in `luma`.
    func encode(_ encoder: MTLComputeCommandEncoder, luma: MTLTexture, chroma: MTLTexture, origin: (x: Int, y: Int),
                tenBit: Bool, videoRange: Bool) -> Planes {
        var planes = Planes(luma: luma, chroma: chroma, lumaOrigin: origin, chromaOrigin: (x: origin.x / 2, y: origin.y / 2))
        guard let recipe = PictureEnhancementRecipe.of(level, afterML: afterML) else {
            hasPast = false
            return planes
        }
        let before = turn
        turn = 1 - turn
        // One 8-bit code on the plane's scale of 0 to 1. A 10-bit plane holds its codes in the high bits of 16.
        let code: Float = tenBit ? 256.0 / 65535.0 : 1.0 / 255.0
        if recipe.noise > 0 {
            clean(encoder, recipe, code, from: luma, origin: planes.lumaOrigin, size: (width, height),
                  past: cleanLuma[before], to: cleanLuma[turn])
            clean(encoder, recipe, code, from: chroma, origin: planes.chromaOrigin, size: ((width + 1) / 2, (height + 1) / 2),
                  past: cleanChroma[before], to: cleanChroma[turn])
            hasPast = true
            planes = Planes(luma: cleanLuma[turn], chroma: cleanChroma[turn], lumaOrigin: (x: 0, y: 0), chromaOrigin: (x: 0, y: 0))
        } else {
            hasPast = false
        }
        var params = PictureSharpenParams(
            originX: UInt32(planes.lumaOrigin.x), originY: UInt32(planes.lumaOrigin.y),
            width: UInt32(width), height: UInt32(height), black: videoRange ? 16 * code : 0,
            span: (videoRange ? 219 : 255) * code, fine: recipe.fine, broad: recipe.broad,
            calm: recipe.floor * code * 0.5, clear: recipe.floor * code * 1.5, overshoot: recipe.overshoot)
        encoder.setBytes(&params, length: MemoryLayout<PictureSharpenParams>.size, index: 0)
        FrameChain.dispatch(encoder, kernels.sharpen, textures: [planes.luma, sharpLuma[turn]], grid: (width, height), io: io)
        planes.luma = sharpLuma[turn]
        planes.lumaOrigin = (x: 0, y: 0)
        return planes
    }

    private func clean(_ encoder: MTLComputeCommandEncoder, _ recipe: PictureEnhancementRecipe, _ code: Float,
                       from source: MTLTexture, origin: (x: Int, y: Int), size: (width: Int, height: Int),
                       past: MTLTexture, to target: MTLTexture) {
        // A cropped chroma plane can end a sample early. What lies past its end repeats the last one.
        var params = PictureCleanParams(
            originX: UInt32(origin.x), originY: UInt32(origin.y),
            width: UInt32(max(1, min(size.width, source.width - origin.x))),
            height: UInt32(max(1, min(size.height, source.height - origin.y))),
            outWidth: UInt32(size.width), outHeight: UInt32(size.height),
            noise: recipe.noise * code, spatial: recipe.spatial, temporal: hasPast ? recipe.temporal : 0,
            still: recipe.still * code, moving: recipe.moving * code, slack: code * 0.5, wide: recipe.wide ? 1 : 0)
        encoder.setBytes(&params, length: MemoryLayout<PictureCleanParams>.size, index: 0)
        FrameChain.dispatch(encoder, kernels.clean, textures: [source, past, target], grid: (size.width, size.height), io: io)
    }
}

/// Laid out like `CleanParams` in `PictureEnhancerShaderSource`. Brightness is on the plane's scale of 0 to 1.
struct PictureCleanParams {
    var originX: UInt32
    var originY: UInt32
    var width: UInt32
    var height: UInt32
    var outWidth: UInt32
    var outHeight: UInt32
    var noise: Float
    var spatial: Float
    var temporal: Float
    var still: Float
    var moving: Float
    var slack: Float
    var wide: UInt32
}

/// Laid out like `SharpenParams` in `PictureEnhancerShaderSource`.
struct PictureSharpenParams {
    var originX: UInt32
    var originY: UInt32
    var width: UInt32
    var height: UInt32
    var black: Float
    var span: Float
    var fine: Float
    var broad: Float
    var calm: Float
    var clear: Float
    var overshoot: Float
}

/// Both kernels, compiled once per process and device.
@available(tvOS 26, iOS 26, macOS 26, visionOS 26, *)
final class PictureEnhancerKernels: @unchecked Sendable {
    let clean: MTLComputePipelineState
    let sharpen: MTLComputePipelineState

    private static let cache = MetalPipelineCache<PictureEnhancerKernels>()

    private init(clean: MTLComputePipelineState, sharpen: MTLComputePipelineState) {
        self.clean = clean
        self.sharpen = sharpen
    }

    static func shared(for device: MTLDevice) throws -> PictureEnhancerKernels {
        try cache.resolve(device: device) {
            let library = try device.makeLibrary(source: PictureEnhancerShaderSource.source, options: nil)
            func pipeline(_ name: String) throws -> MTLComputePipelineState {
                guard let function = library.makeFunction(name: name) else {
                    throw FrameChain.Failure("kernel \(name) missing")
                }
                return try device.makeComputePipelineState(function: function)
            }
            return PictureEnhancerKernels(clean: try pipeline("enhanceClean"), sharpen: try pipeline("enhanceSharpen"))
        }
    }
}

enum PictureEnhancerShaderSource {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct CleanParams { uint originX; uint originY; uint width; uint height; uint outWidth; uint outHeight;
                         float noise; float spatial; float temporal; float still; float moving; float slack; uint wide; };
    struct SharpenParams { uint originX; uint originY; uint width; uint height; float black; float span;
                           float fine; float broad; float calm; float clear; float overshoot; };

    // The place `at` of the picture in its plane. Past an edge the last sample repeats.
    inline uint2 placed(int2 at, uint originX, uint originY, uint width, uint height) {
        return uint2(originX + uint(clamp(at.x, 0, int(width) - 1)), originY + uint(clamp(at.y, 0, int(height) - 1)));
    }

    // How far apart two samples are. A luma plane has nothing in .y.
    inline float apart(float2 a, float2 b) {
        float2 gap = fabs(a - b);
        return max(gap.x, gap.y);
    }

    // 1 for the same brightness, 0 from `limit` on.
    inline float alike(float2 a, float2 b, float limit) {
        float gap = apart(a, b) / limit;
        float rest = max(0.0f, 1.0f - gap * gap);
        return rest * rest;
    }

    kernel void enhanceClean(constant CleanParams &p [[buffer(0)]],
                             texture2d<float, access::read> src [[texture(0)]],
                             texture2d<float, access::read> past [[texture(1)]],
                             texture2d<float, access::write> dst [[texture(2)]],
                             uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= p.outWidth || gid.y >= p.outHeight) { return; }
        int2 at = int2(gid);
        bool looksBack = p.temporal > 0.0f;
        float2 middle = src.read(placed(at, p.originX, p.originY, p.width, p.height)).xy;
        float2 sum = middle, low = middle, high = middle;
        float total = 1.0f, change = 0.0f;
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                bool cross = x == 0 || y == 0;
                float2 one = middle;
                if (x != 0 || y != 0) {
                    one = src.read(placed(at + int2(x, y), p.originX, p.originY, p.width, p.height)).xy;
                    float weight = alike(one, middle, p.noise) * (cross ? 1.0f : 0.7f);
                    sum += weight * one;
                    total += weight;
                    low = min(low, one);
                    high = max(high, one);
                }
                if (looksBack && cross) {
                    change += apart(one, past.read(placed(at + int2(x, y), 0, 0, p.outWidth, p.outHeight)).xy);
                }
            }
        }
        if (p.wide != 0) {
            for (int k = 0; k < 4; k++) {
                int reach = (k & 1) == 0 ? -2 : 2;
                int2 off = k < 2 ? int2(reach, 0) : int2(0, reach);
                float2 one = src.read(placed(at + off, p.originX, p.originY, p.width, p.height)).xy;
                float weight = alike(one, middle, p.noise) * 0.5f;
                sum += weight * one;
                total += weight;
            }
        }
        float2 result = mix(middle, sum / total, p.spatial);
        if (looksBack) {
            float rests = 1.0f - smoothstep(p.still, p.moving, change / 5.0f);
            float2 before = clamp(past.read(gid).xy, low - p.slack, high + p.slack);
            result = mix(result, before, p.temporal * rests);
        }
        dst.write(float4(result, 0.0f, 1.0f), gid);
    }

    kernel void enhanceSharpen(constant SharpenParams &p [[buffer(0)]],
                               texture2d<float, access::read> src [[texture(0)]],
                               texture2d<float, access::write> dst [[texture(1)]],
                               uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= p.width || gid.y >= p.height) { return; }
        int2 at = int2(gid);
        float middle = src.read(placed(at, p.originX, p.originY, p.width, p.height)).x;
        float low = middle, high = middle, ring = 0.0f, outer = 0.0f;
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                if (x == 0 && y == 0) { continue; }
                float one = src.read(placed(at + int2(x, y), p.originX, p.originY, p.width, p.height)).x;
                low = min(low, one);
                high = max(high, one);
                if (x == 0 || y == 0) { ring += one * 0.25f; }
            }
        }
        for (int k = 0; k < 4; k++) {
            int reach = (k & 1) == 0 ? -2 : 2;
            int2 off = k < 2 ? int2(reach, 0) : int2(0, reach);
            outer += src.read(placed(at + off, p.originX, p.originY, p.width, p.height)).x * 0.25f;
        }
        // Flat areas hold nothing but noise. Next to black and white there is no room to sharpen into.
        float detail = smoothstep(p.calm, p.clear, high - low);
        float dark = saturate((low - p.black) / p.span), bright = saturate((high - p.black) / p.span);
        float room = sqrt(saturate(min(dark, 1.0f - bright) / max(bright, 0.001f)));
        float amount = detail * mix(0.4f, 1.0f, room);
        float result = middle + amount * (p.fine * (middle - ring) + p.broad * (ring - outer));
        float slack = (high - low) * p.overshoot;
        dst.write(float4(saturate(clamp(result, low - slack, high + slack)), 0.0f, 0.0f, 1.0f), gid);
    }
    """
}
#endif
