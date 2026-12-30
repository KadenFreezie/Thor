import SwiftUI
import ImageIO
import Security

/// Turns whatever the phone sent into what the TV shows: a small square, or a short run of them for a moving photo.
/// A moving photo is one tall JPEG with its pictures below each other, which stays far smaller than a GIF and looks better.
enum ProfilePhoto {
    static let side = 240

    struct Ready {
        let still: Data
        var strip: Data?
        var step: Double?
    }

    static func convert(_ data: Data) -> Ready? {
        // The phone already sends photos small and square. If anything below fails, that one will do as it is.
        let asSent = data.count < 200_000 && data.prefix(2) == Data([0xFF, 0xD8]) ? Ready(still: data) : nil
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return asSent }
        let count = min(CGImageSourceGetCount(source), 2000)
        guard count > 0, let first = square(source, 0),
              let still = jpeg(CGSize(width: side, height: side), 0.82, { first.draw(in: $0) }) else { return asSent }
        guard count > 1 else { return Ready(still: still) }
        let plan = MovingPhoto.plan(delays: (0..<count).map { delay(source, $0) })
        guard plan.frames.count > 1 else { return Ready(still: still) }
        var last = (index: 0, image: first)
        let strip = jpeg(CGSize(width: side, height: side * plan.frames.count), 0.75) { all in
            for (place, index) in plan.frames.enumerated() {
                autoreleasepool {
                    if index != last.index, let next = square(source, index) { last = (index, next) }
                    last.image.draw(in: CGRect(x: 0, y: CGFloat(place * side), width: all.width, height: all.width))
                }
            }
        }
        return Ready(still: still, strip: strip, step: plan.step)
    }

    private static func jpeg(_ size: CGSize, _ quality: CGFloat, _ draw: (CGRect) -> Void) -> Data? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: quality) { _ in
            draw(CGRect(origin: .zero, size: size))
        }
    }

    /// One picture, turned the right way up, small, and cut to its middle.
    private static func square(_ source: CGImageSource, _ index: Int) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side * 2,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary)
                ?? CGImageSourceCreateImageAtIndex(source, index, nil) else { return nil }
        let short = min(image.width, image.height)
        let cut = CGRect(x: (image.width - short) / 2, y: (image.height - short) / 2, width: short, height: short)
        return image.cropping(to: cut).map { UIImage(cgImage: $0) }
    }

    private static func delay(_ source: CGImageSource, _ index: Int) -> Double {
        guard let all = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any] else { return 0.1 }
        // GIF, WebP and animated PNG each keep it in a drawer of their own, under the same two names.
        for case let kind as [String: Any] in all.values {
            for name in ["UnclampedDelayTime", "DelayTime"] {
                if let time = kind[name] as? Double, time > 0 { return time }
            }
        }
        return 0.1
    }

    // MARK: Files

    private static func file(_ profile: Profile) -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("face-\(profile.id)-\(profile.stamp).jpg")
    }

    static func keep(_ strip: Data?, for profile: Profile, replacing old: Profile) {
        if let gone = file(old) {
            try? FileManager.default.removeItem(at: gone)
            Spare.remove(gone.lastPathComponent)
        }
        guard let strip, let place = file(profile) else { return }
        try? strip.write(to: place)
        let spare = Spare.add(strip, place.lastPathComponent)
        testLog("Moving photo: \(strip.count / 1024) KB kept, \(spare == errSecSuccess ? "with" : "without") a spare copy (\(spare))")
    }

    /// The pictures of a moving photo. tvOS may empty the folder they are in at any time, and then they come from the spare copy.
    private static func stored(_ place: URL) -> Data? {
        let name = place.lastPathComponent
        if let data = try? Data(contentsOf: place) {
            // From before there were spare copies.
            if !Spare.has(name) { _ = Spare.add(data, name) }
            return data
        }
        guard let data = Spare.read(name) else { return nil }
        testLog("Moving photo: tvOS cleared it, so it comes from the spare copy")
        try? data.write(to: place)
        return data
    }

    /// A second copy in the keychain, the one place with enough room that tvOS never clears.
    private enum Spare {
        private static func item(_ name: String) -> [String: Any] {
            [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "ThorFaces", kSecAttrAccount as String: name]
        }

        static func add(_ data: Data, _ name: String) -> OSStatus {
            remove(name)
            return SecItemAdd(item(name).merging([kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]) { $1 } as CFDictionary, nil)
        }

        static func has(_ name: String) -> Bool { SecItemCopyMatching(item(name) as CFDictionary, nil) == errSecSuccess }

        static func read(_ name: String) -> Data? {
            var out: CFTypeRef?
            return SecItemCopyMatching(item(name).merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
        }

        static func remove(_ name: String) { SecItemDelete(item(name) as CFDictionary) }
    }

    /// Nil when the photo doesn't move, or when both copies are gone. The still one is always there.
    static func frames(of profile: Profile) -> [UIImage]? {
        guard profile.step != nil, let place = file(profile) else { return nil }
        // The menu and the list of profiles show the same picture in several places.
        let name = place.lastPathComponent as NSString
        if let known = opened.object(forKey: name) as? [UIImage] { return known }
        guard let data = stored(place), let all = frames(data) else {
            testLog("Moving photo: it is gone, so it stands still. Sending it again from the phone brings it back")
            return nil
        }
        opened.setObject(all as NSArray, forKey: name, cost: all.count * side * side * 4)
        return all
    }

    /// Moving photos that were opened already.
    private static let opened: NSCache<NSString, NSArray> = {
        let cache = NSCache<NSString, NSArray>()
        cache.totalCostLimit = 80_000_000
        return cache
    }()

    @MainActor private static var smalls: [String: (strip: Data, step: Double)] = [:]

    /// A copy small enough to sync: half the size, and every other picture of a long one.
    @MainActor static func small(of profile: Profile) -> (strip: Data, step: Double)? {
        guard let step = profile.step else { return nil }
        let name = "\(profile.id)-\(profile.stamp)"
        if let known = smalls[name] { return known }
        guard let all = frames(of: profile), !all.isEmpty else { return nil }
        let every = (all.count + 47) / 48, width = side / 2
        let some = stride(from: 0, to: all.count, by: every).map { all[$0] }
        guard let data = jpeg(CGSize(width: width, height: width * some.count), 0.6, { whole in
            for (place, image) in some.enumerated() { image.draw(in: CGRect(x: 0, y: CGFloat(place * width), width: whole.width, height: whole.width)) }
        }), data.count < 200_000 else { return nil }
        let new = (strip: data, step: step * Double(every))
        smalls[name] = new
        return new
    }

    /// The file of a moving photo, for a backup.
    static func strip(of profile: Profile) -> Data? { profile.step == nil ? nil : file(profile).flatMap(stored) }

    static func frames(_ strip: Data) -> [UIImage]? {
        // Opened as a whole and once. Otherwise each picture would open the whole strip again when its turn comes.
        let now = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source = CGImageSourceCreateWithData(strip as CFData, nil), let all = CGImageSourceCreateImageAtIndex(source, 0, now),
              all.width > 0, all.height >= all.width * 2 else { return nil }
        return (0..<(all.height / all.width)).compactMap {
            all.cropping(to: CGRect(x: 0, y: $0 * all.width, width: all.width, height: all.width)).map { UIImage(cgImage: $0) }
        }
    }
}

/// Plays a run of pictures without end.
struct MovingImage: UIViewRepresentable {
    let frames: [UIImage]
    let step: Double

    /// Starts again whenever it comes back on screen: tvOS stops it when Thor goes to the background, or when the player lies over it.
    final class Player: UIImageView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            NotificationCenter.default.addObserver(self, selector: #selector(again), name: UIApplication.didBecomeActiveNotification, object: nil)
        }

        required init?(coder: NSCoder) { fatalError("Not from a file") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            again()
        }

        @objc private func again() {
            guard window != nil, animationImages != nil else { return }
            stopAnimating()
            startAnimating()
        }
    }

    func makeUIView(context: Context) -> Player {
        let view = Player(frame: .zero)
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        show(in: view)
        return view
    }

    func updateUIView(_ view: Player, context: Context) { if view.animationImages?.first !== frames.first { show(in: view) } }

    private func show(in view: UIImageView) {
        view.image = frames.first
        view.animationImages = frames
        view.animationDuration = step * Double(frames.count)
        view.startAnimating()
    }
}

/// A profile's round picture: moving, still, or the initial on its colour.
struct Face: View {
    let profile: Profile
    let size: CGFloat
    @State private var frames: [UIImage]?

    /// The same eight as on the phone's page.
    static let colors: [Color] = [(63, 111, 143), (123, 79, 140), (168, 88, 58), (63, 122, 87), (154, 63, 76), (138, 114, 51), (75, 85, 160), (94, 100, 104)]
        .map { Color(red: $0.0 / 255, green: $0.1 / 255, blue: $0.2 / 255) }

    var body: some View {
        ZStack {
            Self.colors[abs(profile.color) % Self.colors.count]
            if let frames, let step = profile.step {
                MovingImage(frames: frames, step: step)
            } else if let still = profile.photo.flatMap(UIImage.init(data:)) {
                Image(uiImage: still).resizable().aspectRatio(contentMode: .fill)
            } else {
                Text(String(profile.name.prefix(1)).uppercased()).font(.system(size: size * 0.42, weight: .heavy)).foregroundStyle(Color.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .task(id: "\(profile.id)|\(profile.stamp)") {
            let profile = self.profile
            frames = await Task.detached(priority: .userInitiated) { ProfilePhoto.frames(of: profile) }.value
        }
    }
}
