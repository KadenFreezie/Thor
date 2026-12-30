import SwiftUI
import Security

/// Tells Trakt and Simkl what is being watched, for the profiles that connected an account there.
/// Everything goes straight from this Apple TV to them. The keys to an account never leave it, not in a backup either.
@MainActor @Observable
final class Tracker {
    struct Linking {
        let service: TrackService
        /// Nil until the service has sent one.
        var code: TrackCode?
    }

    /// The keys, by profile and service.
    private var links: [String: [String: TrackKeys]] = Demo.isOn ? [:] : KeyShelf.load()
    /// The account being connected right now.
    private(set) var linking: Linking?
    /// How the last thing went, by profile and service.
    private var news: [String: String] = [:]

    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private var session = TrackSession()
    @ObservationIgnored private var lanes: [TrackService: TrackQueue] = [:]
    @ObservationIgnored private var running: Set<TrackService> = []
    /// Trakt's own numbers for what was already looked up, and what it doesn't know.
    @ObservationIgnored private var numbers: [String: Int] = [:]
    @ObservationIgnored private var strangers: Set<String> = []
    /// Keeps nothing on disk.
    @ObservationIgnored private let web = URLSession(configuration: .ephemeral)

    func isOn(_ service: TrackService, _ profile: String) -> Bool { links[profile]?[service.rawValue] != nil }
    func word(_ service: TrackService, _ profile: String) -> String? { news["\(profile)|\(service.rawValue)"] }
    func summary(_ profile: String) -> String {
        let on = TrackService.offered.filter { isOn($0, profile) }.map(\.name)
        return on.isEmpty ? "Off" : on.joined(separator: ", ")
    }

    private func say(_ text: String?, _ service: TrackService, _ profile: String) { news["\(profile)|\(service.rawValue)"] = text }

    private func keep(_ keys: TrackKeys?, _ service: TrackService, _ profile: String) {
        links[profile, default: [:]][service.rawValue] = keys
        if links[profile]?.isEmpty == true { links[profile] = nil }
        KeyShelf.save(links)
    }

    /// Status 0 is no answer at all.
    private func ask(_ request: URLRequest) async -> (data: Data, status: Int, wait: String?) {
        guard let (data, response) = try? await web.data(for: request), let http = response as? HTTPURLResponse else { return (Data(), 0, nil) }
        return (data, http.statusCode, http.value(forHTTPHeaderField: "Retry-After"))
    }

    /// Asks for one of Trakt's lists. Only the viewer's own ones say who is asking.
    func request(_ list: TraktList, _ profile: String) -> URLRequest? {
        guard let client = TrackService.trakt.client else { return nil }
        if !list.isOwn { return TrackService.look(list.path, list.query, client: client, version: AppModel.version) }
        return read(.trakt, list.path, list.query, profile)
    }

    /// Nil when the profile isn't connected there.
    func read(_ service: TrackService, _ path: String, _ query: [(String, String)] = [], _ profile: String) -> URLRequest? {
        guard let client = service.client, let keys = links[profile]?[service.rawValue] else { return nil }
        return service.read(path, query, keys: keys, client: client, version: AppModel.version)
    }

    // MARK: Connecting

    func connect(_ service: TrackService, _ profile: String) {
        cancel()
        guard !Demo.isOn, let client = service.client else { return }
        say(nil, service, profile)
        linking = Linking(service: service)
        // The screen saver would take the code away.
        UIApplication.shared.isIdleTimerDisabled = true
        asking = Task { [weak self] in
            let problem = await self?.link(service, client, profile)
            guard !Task.isCancelled, let self else { return }
            self.say(problem, service, profile)
            testLog("\(service.name): \(problem ?? "connected")")
            self.cancel()
        }
    }

    /// Returns what went wrong, or nothing once it is connected.
    private func link(_ service: TrackService, _ client: String, _ profile: String) async -> String? {
        let first = await ask(service.askForCode(client: client, version: AppModel.version))
        guard !Task.isCancelled else { return nil }
        guard first.status == 200, let code = try? TrackService.code(first.data) else {
            return first.status == 0 ? "Couldn't reach \(service.name). Try again" : "\(service.name) gave no code (\(first.status)). Try again later"
        }
        linking?.code = code
        var wait = code.interval
        let end = Date().addingTimeInterval(code.expires)
        while Date() < end {
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return nil }
            let answer = await ask(service.askForKeys(code, client: client, version: AppModel.version))
            guard !Task.isCancelled else { return nil }
            // No answer this time. The next one may come through.
            if answer.status == 0 { continue }
            switch service.reply(answer.data, answer.status) {
            case .waiting: break
            case .slower: wait += 5
            case .granted(let keys): keep(keys, service, profile); return nil
            case .expired: return "That code ran out. Try again"
            case .denied: return "\(service.name) says you turned it down"
            case .readOnly: return "\(service.name) didn't let Thor add anything. Try again"
            case .broken(let status): return "\(service.name) answered with error \(status). Try again later"
            }
        }
        return "That code ran out. Try again"
    }

    func cancel() {
        asking?.cancel()
        asking = nil
        guard linking != nil else { return }
        linking = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func disconnect(_ service: TrackService, _ profile: String) {
        guard let keys = links[profile]?[service.rawValue] else { return }
        keep(nil, service, profile)
        say(nil, service, profile)
        guard let client = service.client else { return }
        // Thor has already forgotten the keys. This has the service forget them too.
        Task { _ = await ask(service.revoke(keys, client: client, version: AppModel.version)) }
    }

    /// The profile is gone.
    func forget(profile: String) { for service in TrackService.allCases { disconnect(service, profile) } }

    // MARK: Telling

    /// The player calls this all the time. Only the moments that matter go any further.
    func report(_ item: Playable, _ state: TrackSession.State, seconds: Int, duration: Int, _ app: AppModel) {
        let profile = app.household.activeID
        guard links[profile] != nil, let event = session.report(item.id, state, seconds: seconds, duration: duration) else { return }
        for service in TrackService.offered where isOn(service, profile) {
            lanes[service, default: TrackQueue()].add(TrackQueue.Job(event: event, item: item, profile: profile))
            run(service, app)
        }
    }

    /// One thing after the other, because both take only one a second.
    private func run(_ service: TrackService, _ app: AppModel) {
        guard running.insert(service).inserted else { return }
        // Leaving Thor in the middle of a film is the moment that has to get through.
        let stay = Stay()
        Task {
            while let head = lanes[service]?.first {
                // Pause and play in quick succession become one.
                if head.event.action != .stop { try? await Task.sleep(for: .seconds(1.5)) }
                guard let job = lanes[service]?.next() else { break }
                await send(job, service, app)
                try? await Task.sleep(for: .seconds(1.1))
            }
            running.remove(service)
            stay.end()
        }
    }

    private func send(_ job: TrackQueue.Job, _ service: TrackService, _ app: AppModel) async {
        guard let client = service.client, let thing = await app.watched(as: job.item) else { return }
        // The keys were turned away and need replacing, and that has been done once.
        var stale = false, renewed = false, tries = 0
        while true {
            // Disconnected meanwhile.
            guard var keys = links[job.profile]?[service.rawValue] else { return }
            var outcome = TrackService.Outcome.done
            if stale || keys.isOld(at: Date()) {
                switch await renew(keys, service, client, job.profile) {
                case .done:
                    keys = links[job.profile]?[service.rawValue] ?? keys
                    renewed = renewed || stale
                    stale = false
                case .locked: return
                // Old ones that still work will do for now.
                case let other: if stale || keys.expires < Date() { outcome = other }
                }
            }
            if outcome == .done { outcome = await tell(job.event, thing, service, client, keys) }
            testLog("\(service.name): \(job.event.action.rawValue) at \(Int(job.event.progress))%, \(outcome)")
            switch outcome {
            case .done:
                let seen = job.event.action == .stop && job.event.progress >= TrackEvent.watched
                say("\(seen ? "Added" : "Last sent"): \(thing.title)", service, job.profile)
                return
            case .locked:
                if renewed { lose(service, job.profile); return }
                stale = true
            case .later(let wait):
                // That something started or paused is old news by then.
                guard job.event.action == .stop, tries < 4 else { return }
                tries += 1
                try? await Task.sleep(for: .seconds(wait))
            case .unknown:
                say("Couldn't find \(thing.title)", service, job.profile)
                return
            case .refused(let status):
                say("Didn't take \(thing.title) (\(status))", service, job.profile)
                return
            }
        }
    }

    private func tell(_ event: TrackEvent, _ thing: Watched, _ service: TrackService, _ client: String, _ keys: TrackKeys) async -> TrackService.Outcome {
        var number: Int?
        if service == .trakt, thing.kind != .movie || thing.tmdb == nil {
            let found = await find(thing, client, keys)
            guard let known = found.number else { return found.outcome }
            number = known
        }
        guard let request = service.tell(event, thing, trakt: number, keys: keys, client: client, version: AppModel.version) else { return .unknown }
        let answer = await ask(request)
        return TrackService.outcome(answer.status, answer.data, wait: answer.wait)
    }

    /// Trakt's number for a film without one from the provider, or for an episode.
    private func find(_ thing: Watched, _ client: String, _ keys: TrackKeys) async -> (number: Int?, outcome: TrackService.Outcome) {
        let name = "\(thing)"
        if let known = numbers[name] { return (known, .done) }
        if strangers.contains(name) { return (nil, .unknown) }
        func look(_ path: String, _ query: [(String, String)] = []) async -> (data: Data, outcome: TrackService.Outcome) {
            let answer = await ask(TrackService.find(path, query, keys: keys, client: client, version: AppModel.version))
            return (answer.data, TrackService.outcome(answer.status, answer.data, wait: answer.wait))
        }
        let kind = thing.kind == .movie ? "movie" : "show"
        var number: Int?
        if let tmdb = thing.tmdb {
            let page = await look("search/tmdb/\(tmdb)", [("type", kind)])
            if page.outcome != .done, page.outcome != .unknown { return (nil, page.outcome) }
            number = TrackService.looked(up: page.data)
        }
        for path in ["search/\(kind)/exact", "search/\(kind)"] where number == nil {
            let words = path.hasSuffix("exact") ? thing.title : TrackService.searchable(thing.title)
            let page = await look(path, [("query", words)])
            if page.outcome != .done, page.outcome != .unknown { return (nil, page.outcome) }
            number = TrackService.pick(page.data, for: thing)
        }
        if let show = number, case .episode(let season, let episode) = thing.kind {
            let page = await look("shows/\(show)/seasons/\(season)/episodes/\(episode)")
            if page.outcome != .done, page.outcome != .unknown { return (nil, page.outcome) }
            number = TrackService.episode(page.data)
        }
        if let number { numbers[name] = number; return (number, .done) }
        strangers.insert(name)
        return (nil, .unknown)
    }

    /// Trakt's keys for this work only once, so the new ones are saved before anything else happens.
    private func renew(_ keys: TrackKeys, _ service: TrackService, _ client: String, _ profile: String) async -> TrackService.Outcome {
        let answer = await ask(service.renew(keys, client: client, version: AppModel.version))
        // Disconnected or connected anew while the answer was on its way.
        guard links[profile]?[service.rawValue] == keys else { return .done }
        if answer.status == 200, let new = TrackService.keys(answer.data, old: keys) { keep(new, service, profile); return .done }
        if answer.status == 400 || answer.status == 401 { lose(service, profile); return .locked }
        return .later(15)
    }

    private func lose(_ service: TrackService, _ profile: String) {
        testLog("\(service.name): the connection is no longer valid")
        keep(nil, service, profile)
        say("The connection ended. Connect again", service, profile)
    }
}

/// Asks tvOS for a moment more when Thor is being left.
@MainActor
final class Stay {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "Tracking") { [weak self] in
            Task { @MainActor in self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// Like the logins, the keys live in the keychain, and in the app's own preferences where a sideloading certificate allows no keychain.
private enum KeyShelf {
    private static let standby = "trackers"
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "OdinTV",
        kSecAttrAccount as String: "trackers",
    ]

    static func load() -> [String: [String: TrackKeys]] {
        var q = query
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        let found = SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
        return (found ?? UserDefaults.standard.data(forKey: standby)).flatMap { try? JSONDecoder().decode([String: [String: TrackKeys]].self, from: $0) } ?? [:]
    }

    static func save(_ links: [String: [String: TrackKeys]]) {
        guard !Demo.isOn else { return }
        guard !links.isEmpty, let data = try? JSONEncoder().encode(links) else {
            SecItemDelete(query as CFDictionary)
            UserDefaults.standard.removeObject(forKey: standby)
            return
        }
        // Only on this Apple TV: Apple doesn't want such keys anywhere else.
        let new: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var saved = SecItemUpdate(query as CFDictionary, new as CFDictionary) == errSecSuccess
        if !saved {
            SecItemDelete(query as CFDictionary)
            saved = SecItemAdd(query.merging(new) { $1 } as CFDictionary, nil) == errSecSuccess
        }
        if saved { UserDefaults.standard.removeObject(forKey: standby) } else { UserDefaults.standard.set(data, forKey: standby) }
    }
}

/// Settings > Movies and TV > Trakt and Simkl.
struct TrackingRows: View {
    @Environment(AppModel.self) private var model
    @State private var asked = false
    @State private var leaving: TrackService?

    var body: some View {
        let tracker = model.tracker, profile = model.profile
        VStack(alignment: .leading, spacing: 12) {
            PanelHeading(text: "Accounts for \(profile.name)")
            ForEach(TrackService.offered) { service in
                let on = tracker.isOn(service, profile.id), waiting = tracker.linking?.service == service
                PanelRow(title: service.name,
                         note: waiting ? "Click to cancel" : tracker.word(service, profile.id) ?? (on ? "Click to disconnect" : "Click to connect your account"),
                         value: waiting ? "Waiting" : on ? "On" : "Off") {
                    if waiting { tracker.cancel() } else if on { leaving = service; asked = true } else { tracker.connect(service, profile.id) }
                }
                if waiting { invitation(service, tracker.linking?.code) }
            }
            Group {
                Text("Once connected, Thor sends the movie or episode you're playing, how far you are, and when you pause or stop. From 80 percent on it counts as watched. Live TV is never sent.")
                Text("Thor uses Trakt but is not endorsed or certified by Trakt.")
            }
            .font(.system(size: 22)).foregroundStyle(Theme.faint).padding(.horizontal, 34).padding(.top, 10)
        }
        .onDisappear { tracker.cancel() }
        .alert("Disconnect \(leaving?.name ?? "")?", isPresented: $asked) {
            Button("Disconnect", role: .destructive) { if let leaving { tracker.disconnect(leaving, profile.id) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Thor stops adding what you watch. What is already in your profile there stays.")
        }
    }

    private func invitation(_ service: TrackService, _ code: TrackCode?) -> some View {
        HStack(spacing: 34) {
            ZStack {
                if let code, let picture = PhoneCode.draw(code.link) {
                    Image(uiImage: picture).interpolation(.none).resizable().aspectRatio(contentMode: .fit).padding(17)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .accessibilityLabel("Code for connecting \(service.name)")
                } else { ProgressView() }
            }
            .frame(width: 240, height: 240)
            if let code {
                VStack(alignment: .leading, spacing: 10) {
                    Text(code.whole == nil ? "Scan this with your phone, then type" : "Scan this with your phone, and check that it says")
                        .font(.system(size: 24)).foregroundStyle(Theme.secondary)
                    Text(code.user).font(.system(size: 50, weight: .heavy, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.6)
                    Text("Or go to \(code.page.replacingOccurrences(of: "https://", with: ""))").font(.system(size: 24)).foregroundStyle(Theme.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }
}
