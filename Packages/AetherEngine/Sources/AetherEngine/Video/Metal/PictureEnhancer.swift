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
/// Four kernels, the first three for brightness and for color alike:
/// - `enhanceMeasure` and `enhanceSettle` find how grainy the picture is, from one spot in every 16 x 16. What
///   they find sets how far the cleaning goes, so a clean channel keeps its texture. It stays on the GPU.
/// - `enhanceClean` evens out the edges of compression blocks, averages a sample with the neighbours that are
///   close to it, and then, where nothing moved, with the same place in the frame before. What moves is left to
///   the frame it is in, so a ball has no trail. Frames may come in decode order, which doesn't matter to a
///   spot that stands still.
/// - `enhanceSharpen` adds detail back to what is cleaned, at edges that stand out from the grain, and keeps
///   every sample within the range of its neighbours, so that lines and score graphics get no halo.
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
    /// The grain that was found, one for brightness and one for color, and what it is counted in.
    private let lumaGrain: MTLBuffer
    private let chromaGrain: MTLBuffer
    private let counts: MTLBuffer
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
        // Zeroed here: what a new buffer holds is anyone's guess.
        func zeros(_ length: Int) throws -> MTLBuffer {
            guard let buffer = device.makeBuffer(length: length, options: .storageModeShared) else {
                throw FrameChain.Failure("buffer of \(length) bytes not allocated")
            }
            memset(buffer.contents(), 0, length)
            return buffer
        }
        cleanLuma = try pair(width, height, .r16Unorm)
        cleanChroma = try pair((width + 1) / 2, (height + 1) / 2, .rg16Unorm)
        sharpLuma = try pair(width, height, .r16Unorm)
        lumaGrain = try zeros(MemoryLayout<PictureGrain>.stride)
        chromaGrain = try zeros(MemoryLayout<PictureGrain>.stride)
        counts = try zeros(PictureEnhancerShaderSource.bins * MemoryLayout<UInt32>.stride)
    }

    /// The grain in brightness and in color as last found, in 8-bit codes. For the log only: the GPU may be
    /// writing it just now.
    var grain: (luma: Float, chroma: Float) {
        (lumaGrain.contents().load(as: PictureGrain.self).level, chromaGrain.contents().load(as: PictureGrain.self).level)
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
        // Color has no black to leave out of the count.
        clean(encoder, recipe, code, black: videoRange ? 18 : 2, from: luma, origin: planes.lumaOrigin, size: (width, height),
              past: cleanLuma[before], to: cleanLuma[turn], grain: lumaGrain)
        clean(encoder, recipe, code, black: 0, from: chroma, origin: planes.chromaOrigin,
              size: ((width + 1) / 2, (height + 1) / 2), past: cleanChroma[before], to: cleanChroma[turn], grain: chromaGrain)
        hasPast = true
        planes = Planes(luma: cleanLuma[turn], chroma: cleanChroma[turn], lumaOrigin: (x: 0, y: 0), chromaOrigin: (x: 0, y: 0))
        var params = PictureSharpenParams(
            width: UInt32(width), height: UInt32(height), code: code, black: videoRange ? 16 * code : 0,
            span: (videoRange ? 219 : 255) * code, fine: recipe.fine, broad: recipe.broad,
            floor: recipe.floor, aboveGrain: recipe.aboveGrain, overshoot: recipe.overshoot)
        encoder.setBytes(&params, length: MemoryLayout<PictureSharpenParams>.size, index: 0)
        encoder.setBuffer(lumaGrain, offset: 0, index: 1)
        FrameChain.dispatch(encoder, kernels.sharpen, textures: [planes.luma, sharpLuma[turn]], grid: (width, height), io: io)
        planes.luma = sharpLuma[turn]
        return planes
    }

    /// Measures one plane's grain and cleans it accordingly. `black` is in codes: spots darker than it don't count.
    private func clean(_ encoder: MTLComputeCommandEncoder, _ recipe: PictureEnhancementRecipe, _ code: Float, black: Float,
                       from source: MTLTexture, origin: (x: Int, y: Int), size: (width: Int, height: Int),
                       past: MTLTexture, to target: MTLTexture, grain: MTLBuffer) {
        // A cropped chroma plane can end a sample early. What lies past its end repeats the last one.
        var params = PictureCleanParams(
            originX: UInt32(origin.x), originY: UInt32(origin.y),
            width: UInt32(max(1, min(size.width, source.width - origin.x))),
            height: UInt32(max(1, min(size.height, source.height - origin.y))),
            outWidth: UInt32(size.width), outHeight: UInt32(size.height),
            code: code, black: black, spatial: recipe.spatial, reach: recipe.reach,
            temporal: hasPast ? recipe.temporal : 0, least: recipe.least, most: recipe.most, ringing: recipe.ringing,
            // VideoToolbox's enlarging moved the blocks off their grid.
            block: afterML ? 0 : recipe.block, around: recipe.around)
        // Set once for all three: the encoder keeps it from one dispatch to the next.
        encoder.setBytes(&params, length: MemoryLayout<PictureCleanParams>.size, index: 0)
        encoder.setBuffer(grain, offset: 0, index: 1)
        encoder.setBuffer(counts, offset: 0, index: 2)
        let step = PictureEnhancerShaderSource.step
        FrameChain.dispatch(encoder, kernels.measure, textures: [source, past],
                            grid: (max(1, size.width / step), max(1, size.height / step)), io: io)
        FrameChain.dispatch(encoder, kernels.settle, textures: [], grid: (1, 1), io: io)
        FrameChain.dispatch(encoder, kernels.clean, textures: [source, past, target], grid: (size.width, size.height), io: io)
    }
}

/// Laid out like `Grain` in `PictureEnhancerShaderSource`: how strong the grain is, in 8-bit codes (one standard
/// deviation), and 1 once it was found at all.
struct PictureGrain {
    var level: Float
    var known: Float
}

/// Laid out like `CleanParams` in `PictureEnhancerShaderSource`. Brightness is in 8-bit codes, `code` is one of them
/// on the plane's scale of 0 to 1.
struct PictureCleanParams {
    var originX: UInt32
    var originY: UInt32
    var width: UInt32
    var height: UInt32
    var outWidth: UInt32
    var outHeight: UInt32
    var code: Float
    var black: Float
    var spatial: Float
    var reach: Float
    var temporal: Float
    var least: Float
    var most: Float
    var ringing: Float
    var block: Float
    var around: Int32
}

/// Laid out like `SharpenParams` in `PictureEnhancerShaderSource`.
struct PictureSharpenParams {
    var width: UInt32
    var height: UInt32
    var code: Float
    var black: Float
    var span: Float
    var fine: Float
    var broad: Float
    var floor: Float
    var aboveGrain: Float
    var overshoot: Float
}

/// The kernels, compiled once per process and device.
@available(tvOS 26, iOS 26, macOS 26, visionOS 26, *)
final class PictureEnhancerKernels: @unchecked Sendable {
    let measure: MTLComputePipelineState
    let settle: MTLComputePipelineState
    let clean: MTLComputePipelineState
    let sharpen: MTLComputePipelineState

    private static let cache = MetalPipelineCache<PictureEnhancerKernels>()

    private init(measure: MTLComputePipelineState, settle: MTLComputePipelineState, clean: MTLComputePipelineState,
                 sharpen: MTLComputePipelineState) {
        self.measure = measure
        self.settle = settle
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
            return PictureEnhancerKernels(measure: try pipeline("enhanceMeasure"), settle: try pipeline("enhanceSettle"),
                                          clean: try pipeline("enhanceClean"), sharpen: try pipeline("enhanceSharpen"))
        }
    }
}

enum PictureEnhancerShaderSource {
    /// Spots are this far apart, and sorted into this many steps of an eighth of a code. Both are in the shaders too.
    static let step = 16
    static let bins = 128

    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Grain { float level; float known; };
    struct CleanParams { uint originX; uint originY; uint width; uint height; uint outWidth; uint outHeight;
                         float code; float black; float spatial; float reach; float temporal; float least; float most;
                         float ringing; float block; int around; };
    struct SharpenParams { uint width; uint height; float code; float black; float span; float fine; float broad;
                           float faintest; float aboveGrain; float overshoot; };

    constant int binCount = 128;
    constant float binsPerCode = 8.0f;

    // The place `at` of the picture in its plane. Past an edge the last sample repeats.
    inline uint2 placed(int2 at, uint originX, uint originY, uint width, uint height) {
        return uint2(originX + uint(clamp(at.x, 0, int(width) - 1)), originY + uint(clamp(at.y, 0, int(height) - 1)));
    }

    // Left, right, up and down.
    inline int2 aside(int k) { return k < 2 ? int2(k * 2 - 1, 0) : int2(0, k * 2 - 5); }

    // The larger of both channels. A luma plane has nothing in .y.
    inline float larger(float2 a) { return max(a.x, a.y); }

    inline float2 sampled(texture2d<float, access::read> src, constant CleanParams &p, int2 at) {
        return src.read(placed(at, p.originX, p.originY, p.width, p.height)).xy;
    }

    // How grainy one spot is. Texture that stands still is the same in the frame before, and something flat that
    // moves has no texture, so the lower of both measures is mostly grain.
    kernel void enhanceMeasure(constant CleanParams &p [[buffer(0)]],
                               device atomic_uint *bins [[buffer(2)]],
                               texture2d<float, access::read> src [[texture(0)]],
                               texture2d<float, access::read> past [[texture(1)]],
                               uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= max(1u, p.outWidth / 16u) || gid.y >= max(1u, p.outHeight / 16u)) { return; }
        int2 corner = int2(gid) * 16 + int2(5, 5);
        float2 rough = float2(0.0f), change = float2(0.0f), sum = float2(0.0f);
        for (int k = 0; k < 4; k++) {
            int2 at = corner + int2((k & 1) * 5, (k >> 1) * 5);
            float2 bent = float2(0.0f);
            for (int y = -1; y <= 1; y++) {
                for (int x = -1; x <= 1; x++) {
                    float2 one = sampled(src, p, at + int2(x, y) * 3);
                    float weight = (x == 0 ? 2.0f : -1.0f) * (y == 0 ? 2.0f : -1.0f);
                    bent += one * weight;
                    sum += one;
                    if (p.temporal > 0.0f) {
                        change += fabs(one - past.read(placed(at + int2(x, y) * 3, 0u, 0u, p.outWidth, p.outHeight)).xy);
                    }
                }
            }
            rough += fabs(bent);
        }
        // Both as one standard deviation in codes: 0.8 of it is what the average sample is off, and a little less the calmer third.
        float found = larger(rough) / (4.0f * 6.0f * 0.75f * p.code);
        if (p.temporal > 0.0f) { found = min(found, larger(change) / (36.0f * 0.75f * p.code)); }
        if (sum.x < 36.0f * p.black * p.code) { return; }
        int bin = clamp(int(found * binsPerCode), 0, binCount - 1);
        atomic_fetch_add_explicit(&bins[bin], 1u, memory_order_relaxed);
    }

    // What the calmer third of all spots stays below, for moving texture looks like grain. Taken over slowly so that the cleaning doesn't pump. Empties the count for the next plane.
    kernel void enhanceSettle(device Grain &grain [[buffer(1)]],
                              device atomic_uint *bins [[buffer(2)]],
                              uint2 gid [[thread_position_in_grid]]) {
        if (gid.x != 0u || gid.y != 0u) { return; }
        uint counted[128];
        uint total = 0u;
        for (int i = 0; i < binCount; i++) {
            counted[i] = atomic_load_explicit(&bins[i], memory_order_relaxed);
            atomic_store_explicit(&bins[i], 0u, memory_order_relaxed);
            total += counted[i];
        }
        // A black picture says nothing.
        if (total < 32u) { return; }
        float wanted = float(total) * 0.35f, passed = 0.0f, found = 0.0f;
        for (int i = 0; i < binCount; i++) {
            float here = float(counted[i]);
            if (passed + here >= wanted) {
                found = (float(i) + (wanted - passed) / max(here, 1.0f)) / binsPerCode;
                break;
            }
            passed += here;
        }
        grain.level = grain.known > 0.0f ? mix(grain.level, found, 0.15f) : found;
        grain.known = 1.0f;
    }

    // What a sample by the edge of an 8 x 8 compression block is off by, along one axis. Only for a small step between
    // two sides that are calm themselves: a real edge is larger, and texture isn't calm. Steps below `reached` are left to
    // the averaging, which goes across them.
    inline float2 blocky(texture2d<float, access::read> src, constant CleanParams &p, int2 at, int2 axis, uint place, float reached) {
        uint spot = place & 7u;
        if (spot > 1u && spot < 6u) { return float2(0.0f); }
        int away = spot < 2u ? int(spot) : 7 - int(spot);
        int2 over = spot < 2u ? int2(-axis.x, -axis.y) : axis;
        int2 edge = at + over * away;
        float2 mine = sampled(src, p, edge), other = sampled(src, p, edge + over);
        float2 gap = other - mine;
        float2 inside = max(fabs(mine - sampled(src, p, edge - over)), fabs(sampled(src, p, edge + over * 2) - other));
        float2 size = fabs(gap);
        float2 steps = smoothstep(float2(1.0f), float2(2.0f), size / (inside + p.code * 0.5f));
        float limit = p.block * p.code;
        float2 low = 1.0f - smoothstep(float2(limit * 0.7f), float2(limit * 1.3f), size);
        float2 left = smoothstep(float2(0.0f), float2(reached), size);
        return gap * steps * low * left * (away == 0 ? 0.375f : 0.125f);
    }

    kernel void enhanceClean(constant CleanParams &p [[buffer(0)]],
                             device const Grain &grain [[buffer(1)]],
                             texture2d<float, access::read> src [[texture(0)]],
                             texture2d<float, access::read> past [[texture(1)]],
                             texture2d<float, access::write> dst [[texture(2)]],
                             uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= p.outWidth || gid.y >= p.outHeight) { return; }
        int2 at = int2(gid);
        bool looksBack = p.temporal > 0.0f;
        float2 near[25];
        float far[25];
        int n = 0;
        float2 middle = sampled(src, p, at);
        float2 low = float2(1.0f), high = float2(0.0f), least = middle, most = middle, drift = float2(0.0f), change = float2(0.0f);
        for (int y = -2; y <= 2; y++) {
            for (int x = -2; x <= 2; x++) {
                int distance = x * x + y * y;
                if (distance > p.around) { continue; }
                float2 one = distance == 0 ? middle : sampled(src, p, at + int2(x, y));
                near[n] = one;
                far[n] = float(distance);
                n++;
                least = min(least, one);
                most = max(most, one);
                if (distance <= 2) {
                    if (distance != 0) {
                        low = min(low, one);
                        high = max(high, one);
                    }
                    if (looksBack) {
                        float2 gap = one - past.read(placed(at + int2(x, y), 0u, 0u, p.outWidth, p.outHeight)).xy;
                        drift += gap;
                        change += fabs(gap);
                    }
                }
            }
        }
        // What counts as grain here. Compression leaves ripples beside strong edges, up to a block away, so more passes for it there.
        for (int k = 0; k < 4; k++) {
            float2 one = sampled(src, p, at + aside(k) * 5);
            least = min(least, one);
            most = max(most, one);
        }
        float amount = clamp(grain.level, p.least, p.most) * p.code;
        float here = max(amount, larger(most - least) * p.ringing);
        // A speck that no neighbour comes near would be too far off to be averaged away. One that stands out by far more is a light.
        float2 within = clamp(middle, low, high);
        middle = mix(within, middle, smoothstep(float2(here * 2.0f), float2(here * 4.0f), fabs(middle - within)));
        float2 before = middle;
        float rests = 0.0f;
        if (looksBack) {
            // Grain is as often brighter as darker, so its average stays near 0. What moves changes one way, or a lot.
            rests = (1.0f - smoothstep(here * 1.4f, here * 2.6f, larger(change) / 9.0f))
                * (1.0f - smoothstep(here * 1.1f, here * 2.2f, larger(fabs(drift)) / 9.0f));
            before = clamp(past.read(gid).xy, low - here * 0.5f, high + here * 0.5f);
        }
        // Neighbours are held against the frame before where that is good, for it has less grain than this sample.
        float2 likely = mix(middle, before, rests * 0.7f);
        float2 sum = middle;
        float total = 1.0f, limit = max(here * p.reach, 0.0001f);
        for (int i = 0; i < n; i++) {
            if (far[i] == 0.0f) { continue; }
            float gap = larger(fabs(near[i] - likely)) / limit;
            float rest = max(0.0f, 1.0f - gap * gap);
            float weight = rest * rest / (1.0f + 0.15f * far[i]);
            sum += weight * near[i];
            total += weight;
        }
        // Where the frame before helps, less has to come from the neighbours, which keeps texture that stands still.
        float2 result = mix(middle, sum / total, p.spatial * (1.0f - 0.35f * rests));
        if (p.block > 0.0f) {
            result += blocky(src, p, at, int2(1, 0), p.originX + gid.x, limit) + blocky(src, p, at, int2(0, 1), p.originY + gid.y, limit);
        }
        result = mix(result, before, p.temporal * rests);
        dst.write(float4(result, 0.0f, 1.0f), gid);
    }

    kernel void enhanceSharpen(constant SharpenParams &p [[buffer(0)]],
                               device const Grain &grain [[buffer(1)]],
                               texture2d<float, access::read> src [[texture(0)]],
                               texture2d<float, access::write> dst [[texture(1)]],
                               uint2 gid [[thread_position_in_grid]]) {
        if (gid.x >= p.width || gid.y >= p.height) { return; }
        int2 at = int2(gid);
        float middle = src.read(gid).x;
        float low = middle, high = middle, least = middle, most = middle, ring = 0.0f, outer = 0.0f;
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                if (x == 0 && y == 0) { continue; }
                float one = src.read(placed(at + int2(x, y), 0u, 0u, p.width, p.height)).x;
                low = min(low, one);
                high = max(high, one);
                least = low;
                most = high;
                if (x == 0 || y == 0) { ring += one * 0.25f; }
            }
        }
        for (int k = 0; k < 4; k++) {
            float one = src.read(placed(at + aside(k) * 2, 0u, 0u, p.width, p.height)).x;
            float far = src.read(placed(at + aside(k) * 5, 0u, 0u, p.width, p.height)).x;
            least = min(least, min(one, far));
            most = max(most, max(one, far));
            outer += one * 0.25f;
        }
        // Only what stands out from the grain that may be left, and from the ripples beside a strong edge. Next to black and white there is no room to sharpen into.
        float calm = max(max(p.faintest, grain.level * p.aboveGrain) * p.code, (most - least) * 0.2f);
        float detail = smoothstep(calm * 0.5f, calm * 1.5f, high - low);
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
