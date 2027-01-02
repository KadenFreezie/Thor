import UIKit
import os

/// Megabytes Thor can still take before tvOS ends it.
var memoryLeft: Int { os_proc_available_memory() >> 20 }

private func noteError(_ error: NSException) {
    UserDefaults.standard.set(String("\(error.name.rawValue): \(error.reason ?? "")".prefix(160)), forKey: "trailError")
    UserDefaults.standard.synchronize()
}

/// Remembers what the app was doing, so that after a crash it can say so and stay clear of what caused it.
/// There is no Mac to read crash logs with.
@MainActor
enum Trail {
    enum Step: String {
        case browsing = "Browsing", preview = "Playing the picture in the guide", opening = "Opening a channel", watching = "Watching"
        case frameRate = "Changing the TV's frame rate", leaving = "Leaving a channel", multiview = "In multiview", hdr = "Playing in HDR"
    }

    /// Things done without being asked, which would otherwise bring the app down again at every start.
    enum Risk: String, Codable {
        case lastChannel, frameRate, hdr, rewind, aether, aetherTitles, aetherMultiview, fullLayer, speakers, passthrough, readAloud, detail, upscale
        var name: String {
            switch self {
            case .lastChannel: return "Open on the last channel"
            case .frameRate: return "Match the frame rate"
            case .hdr: return "True HDR"
            case .rewind: return "Pause and rewind live TV"
            case .aether: return "AetherEngine"
            case .aetherTitles: return "AetherEngine for movies and episodes"
            case .aetherMultiview: return "AetherEngine in Multiview"
            case .fullLayer: return "Full Dolby Vision layer"
            case .speakers: return "Atmos speakers"
            case .passthrough: return "Pass-through"
            case .readAloud: return "Read subtitles aloud"
            case .detail: return "Find stretched 4K and HD"
            case .upscale: return "Upscale"
            }
        }
    }

    struct Report: Codable {
        let at: Date
        let step: String
        /// What was switched off because of it.
        var off: Risk?
        var error: String?
        /// The version that found it, so that an old one doesn't stay in Settings for good.
        var version: String?
    }

    private static var version: String? { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String }

    private static let store = UserDefaults.standard
    private static var step = Step.browsing
    /// Counts every mark, so that a late one can tell whether anything was marked since, even the same step again.
    private static var turn = 0
    private static var risks: [Risk] = []
    private static var inFront = false
    private static var holds: [Risk: Int] = [:]

    static var report: Report? {
        store.data(forKey: "lastCrash").flatMap { try? JSONDecoder().decode(Report.self, from: $0) }.flatMap { $0.version == version ? $0 : nil }
    }

    /// Called once at the start. Returns what to switch off, if the app went down while doing it.
    static func begin() -> Risk? {
        NSSetUncaughtExceptionHandler(noteError)
        // tvOS ends an app that uses too much memory without any error, but warns it first.
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            testLog("tvOS warns that memory is running out, \(memoryLeft) MB left")
            ArtLoader.shared.lighten()
            UserDefaults.standard.set("The Apple TV was running out of memory", forKey: "trailError")
        }
        guard let last = store.string(forKey: "trail") else { return nil }
        let open = (store.stringArray(forKey: "trailRisks") ?? []).compactMap(Risk.init)
        // The latest of them is the likeliest cause. If it wasn't, the next time finds the other.
        let blame = [Risk.detail, .upscale, .readAloud, .passthrough, .speakers, .fullLayer, .aetherTitles, .aetherMultiview, .aether, .hdr, .frameRate, .rewind, .lastChannel].first(where: open.contains)
        let report = Report(at: Date(), step: last, off: blame, error: store.string(forKey: "trailError"), version: version)
        store.set(try? JSONEncoder().encode(report), forKey: "lastCrash")
        testLog("Last time Thor closed by itself while: \(last)\(report.error.map { " (\($0))" } ?? "")")
        clear()
        return blame
    }

    static func mark(_ next: Step) {
        if next != step { testLog("Now: \(next.rawValue)") }
        turn += 1
        step = next
        if inFront { store.set(next.rawValue, forKey: "trail") }
    }

    /// Leaves the current step only if nothing else has happened since.
    static func mark(_ next: Step, after seconds: Double) {
        let from = turn
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            // By the step alone, a channel that was left and opened again within the time was marked as browsing while it played.
            if turn == from { mark(next) }
        }
    }

    static func risk(_ risk: Risk, for seconds: Double) {
        risks.append(risk)
        save()
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if let i = risks.firstIndex(of: risk) { risks.remove(at: i); save() }
        }
    }

    /// For something that can go wrong at any time while it runs. Lasts until `release`.
    static func hold(_ risk: Risk) {
        holds[risk, default: 0] += 1
        guard !risks.contains(risk) else { return }
        risks.append(risk)
        save()
    }

    /// A moment later, because letting go can go wrong as well.
    static func release(_ risk: Risk) {
        let mark = holds[risk]
        Task {
            try? await Task.sleep(for: .seconds(3))
            guard holds[risk] == mark else { return }
            risks.removeAll { $0 == risk }
            save()
        }
    }

    /// In the background tvOS may end the app at any time, which is no crash.
    static func pause() { inFront = false; risks = []; clear() }
    static func resume() { inFront = true; mark(step) }
    /// In the app switcher, where swiping Thor away is no crash either. With something risky running, it still counts.
    static func rest() {
        guard risks.isEmpty else { return }
        inFront = false
        store.removeObject(forKey: "trail")
    }

    private static func save() { store.set(risks.map(\.rawValue), forKey: "trailRisks") }

    private static func clear() { for key in ["trail", "trailRisks", "trailError"] { store.removeObject(forKey: key) } }
}
