import SwiftUI
import Network
import CoreImage

/// A tiny web server on the home network, running only while its code is on the screen.
/// The address holds a long random word, so nobody finds the page without seeing the TV.
@MainActor @Observable
final class PhoneSetup {
    /// What the code leads to. Nil until the server is up, or without a network.
    private(set) var address: String?
    private(set) var failed = false
    /// Counts what the phone has done, so the screen can answer.
    private(set) var changes = 0
    /// What is going on, for the TV's screen.
    private(set) var note: String?

    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var word = ""
    @ObservationIgnored private var screens = 0
    @ObservationIgnored private weak var model: AppModel?
    /// The channels the editor was last sent, by ID, with their copies: what it asks to change.
    @ObservationIgnored private var sent: [String: [Playable]] = [:]

    func appear(_ model: AppModel) {
        self.model = model
        screens += 1
        UIApplication.shared.isIdleTimerDisabled = true // The screen saver would take the code away.
        if Demo.isOn { address = "http://192.168.1.20:8080/demo/" } else if listener == nil { start() }
    }

    /// Lingers a little: after a login the profiles screen follows, and the phone keeps its page.
    func disappear() {
        screens -= 1
        if screens <= 0 { UIApplication.shared.isIdleTimerDisabled = false; note = nil }
        Task {
            try? await Task.sleep(for: .seconds(8))
            if screens <= 0 { stop() }
        }
    }

    private func start() {
        let letters = Array("abcdefghjkmnpqrstuvwxyz23456789")
        word = String((0..<12).map { _ in letters.randomElement()! })
        failed = false
        guard let listener = try? NWListener(using: .tcp) else { failed = true; return }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self else { return }
                switch state {
                case .ready:
                    guard let port = self.listener?.port?.rawValue, let host = Self.homeAddress() else { self.failed = true; return }
                    self.address = "http://\(host):\(port)/\(self.word)/"
                case .failed: self.stop(); self.failed = true
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated {
                guard let self, self.listener != nil else { connection.cancel(); return }
                connection.start(queue: .main)
                let arriving = Arriving()
                self.listen(to: connection, arriving)
                // Browsers open spare connections and leave them hanging. One that still brings something may go on.
                Task { [weak arriving] in
                    repeat {
                        arriving?.grew = false
                        try? await Task.sleep(for: .seconds(120))
                    } while arriving?.grew == true
                    connection.cancel()
                }
            }
        }
        listener.start(queue: .main)
    }

    private func stop() {
        listener?.cancel()
        listener = nil
        address = nil
    }

    func restart() { stop(); start() }

    /// What came in on one connection. It stays in one place: copying it for every bit that arrives
    /// takes longer and longer, and a large GIF would never get through.
    @MainActor private final class Arriving {
        var inbox = WebInbox()
        var grew = false
    }

    private func listen(to connection: NWConnection, _ arriving: Arriving) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] data, _, ended, error in
            MainActor.assumeIsolated {
                guard let self, error == nil, let data, !data.isEmpty else { connection.cancel(); return }
                arriving.grew = true
                switch arriving.inbox.add(data) {
                case .waiting:
                    if let part = arriving.inbox.progress { self.note = "Receiving, \(Int(part * 100))%" }
                    if ended { connection.cancel(); self.note = nil } else { self.listen(to: connection, arriving) }
                case .refused(let code): self.send(.problem("That can't be sent here.", code: code), on: connection)
                case .ready(let request): Task { self.send(await self.answer(request), on: connection) }
                }
            }
        }
    }

    private func send(_ reply: WebReply, on connection: NWConnection) {
        connection.send(content: reply.bytes, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// The Apple TV's own address, by cable or Wi-Fi.
    private static func homeAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var found: [String: String] = [:]
        var next = list
        while let entry = next?.pointee {
            next = entry.ifa_next
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en"), let address = entry.ifa_addr, address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            var text = [CChar](repeating: 0, count: 64)
            guard getnameinfo(address, socklen_t(MemoryLayout<sockaddr_in>.size), &text, socklen_t(text.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let host = String(cString: text)
            if !host.hasPrefix("169.254.") { found[name] = host }
        }
        return found.sorted { $0.key < $1.key }.first?.value
    }

    // MARK: Answers

    private func answer(_ request: WebRequest) async -> WebReply {
        let parts = request.parts
        guard let model, parts.first == word else { return .problem("Scan the code on the TV again.", code: 404) }
        let fields = request.type.hasPrefix("application/json")
            ? (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:] : [:]
        switch (request.method, parts.dropFirst().first) {
        case ("GET", nil), ("GET", "jellyfin"):
            // Relative links on the page need the slash. Under one of the two names, the page shows only that part.
            guard parts.count > 1 || request.path.hasSuffix("/"), let page = Bundle.main.url(forResource: "setup", withExtension: "html"),
                  let html = try? Data(contentsOf: page) else { return .problem("Scan the code on the TV again.", code: 404) }
            return WebReply(type: "text/html; charset=utf-8", body: html)
        case ("GET", "channels"):
            guard let page = Bundle.main.url(forResource: "channels", withExtension: "html"),
                  let html = try? Data(contentsOf: page) else { return .problem("Scan the code on the TV again.", code: 404) }
            return WebReply(type: "text/html; charset=utf-8", body: html)
        case ("GET", "shield"):
            guard let picture = UIImage(named: "Shield")?.pngData() else { return .problem("No picture.", code: 404) }
            return WebReply(type: "image/png", body: picture)
        case ("POST", "list"): return await list(fields, model)
        case ("POST", "edit"): return await change(fields, model)
        case ("GET", "log"):
            note = "Log sent to your phone"
            return WebReply(type: "text/html; charset=utf-8", body: Data(TestLog.page(TestLog.shared.lines).utf8))
        case ("GET", "licenses"): return WebReply(type: "text/html; charset=utf-8", body: Data(Licenses.page().utf8))
        case ("GET", "state"): return .json(await state(model))
        case ("GET", "photo"):
            guard let id = parts.dropFirst(2).first, let photo = model.household.profiles.first(where: { $0.id == id })?.photo else { return .problem("No photo.", code: 404) }
            return WebReply(type: "image/jpeg", body: photo)
        case ("GET", "backup"):
            guard let file = try? model.backup().file() else { return .problem("The backup couldn't be made.") }
            note = "Backup sent to your phone"
            return WebReply(fileName: "Thor backup.json", body: file)
        case ("POST", "restore"):
            guard model.account != nil else { return .problem("Sign in to your TV login first, then restore.") }
            guard let backup = Backup.read(request.body) else { return .problem("That file isn't a backup from Thor.") }
            let result = model.restore(backup)
            note = result
            changes += 1
            return .json(await state(model).merging(["note": result]) { $1 })
        case ("POST", "login"): return await login(fields, model)
        case ("POST", "jellyfin"): return await jellyfin(fields, model)
        case ("POST", "profile"):
            let groups = fields["groups"] as? [String]
            guard let id = model.saveProfile(fields["id"] as? String, name: fields["name"] as? String ?? "", color: fields["color"] as? Int ?? 0,
                                             kids: fields["kids"] as? Bool ?? false, groups: groups) else {
                return .problem(model.household.isFull ? "There is room for \(Household.most) profiles." : "Give the profile a name.")
            }
            changes += 1
            return .json(await state(model).merging(["saved": id]) { $1 })
        case ("POST", "photo"):
            let body = request.body
            guard let id = request.query["id"], model.household.profiles.contains(where: { $0.id == id }) else { return .problem("That profile is gone. Scan the code again.") }
            note = "Converting the picture"
            guard let ready = await Task.detached(priority: .userInitiated, operation: { ProfilePhoto.convert(body) }).value else {
                let what = "\(request.type.isEmpty ? "unknown type" : request.type), \(body.count / 1024) KB"
                note = "That picture couldn't be read (\(what))"
                return .problem("The TV can't read that picture (\(what)). Try another one.")
            }
            testLog("Profile picture from the phone: \(request.type.isEmpty ? "unknown type" : request.type), \(body.count / 1024) KB, \(ready.strip == nil ? "stands still" : "moves")")
            model.setPhoto(ready, for: id)
            note = ready.strip == nil ? "Photo saved" : "Moving photo saved"
            changes += 1
            return .json(await state(model))
        case ("POST", "delete"):
            guard let id = fields["id"] as? String, model.removeProfile(id) else { return .problem("One profile that isn't for kids has to stay.") }
            changes += 1
            return .json(await state(model))
        case ("POST", "pin"):
            model.setPin(fields["pin"] as? String)
            return .json(await state(model))
        default: return .problem("Nothing here.", code: 404)
        }
    }

    /// What the channel editor shows: the groups, one group's channels, or what a search finds.
    private func list(_ fields: [String: Any], _ model: AppModel) async -> WebReply {
        if let problem = barred(model) { return problem }
        let group = fields["group"] as? String
        let words = (fields["words"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
        do {
            let library = model.library
            var reply: [String: Any] = [:]
            if group == nil {
                let groups = try await model.categories(.live)
                reply["groups"] = groups.filter { words.isEmpty || $0.name.localizedCaseInsensitiveContains(words) }.map { one -> [String: Any] in
                    let was = library.groupNames[Library.groupKey(.live, one.id)]?.was
                    return ["id": one.id, "name": one.name, "was": was ?? "", "hidden": library.isHidden(.live, group: one.id)]
                }
                reply["total"] = groups.count
                reply["shown"] = groups.filter { !library.isHidden(.live, group: $0.id) }.count
            }
            if group != nil || !words.isEmpty {
                let found = try await model.editorChannels(group: group, matching: words.isEmpty || group != nil ? nil : words)
                let names = Dictionary((try await model.categories(.live)).map { ($0.id, $0.name) }) { a, _ in a }
                let now = model.library
                reply["channels"] = found.lines.compactMap { copies -> [String: Any]? in
                    guard let first = copies.first else { return nil }
                    sent[first.id] = copies
                    let own = now.channelNames[first.id]
                    return ["id": first.id, "name": own?.name ?? first.title, "was": own?.was ?? "",
                            "group": first.group.flatMap { names[$0] } ?? "", "hidden": copies.allSatisfy(now.isHidden(channel:))]
                }
                reply["more"] = found.more
            }
            return .json(reply)
        } catch {
            return .problem("The TV couldn't load the list. Try again.")
        }
    }

    /// One group or channel hidden, shown or renamed.
    private func change(_ fields: [String: Any], _ model: AppModel) async -> WebReply {
        if let problem = barred(model) { return problem }
        guard let id = fields["id"] as? String else { return .problem("Nothing to change.") }
        let hidden = fields["hidden"] as? Bool, name = (fields["name"] as? String).map { String($0.prefix(80)) }
        if fields["kind"] as? String == "group" {
            guard let group = (try? await model.categories(.live))?.first(where: { $0.id == id }) else { return .problem("That group is gone. Reload the page.") }
            if let hidden { model.setHidden(hidden, .live, groups: [id]) }
            if let name { model.rename(group: id, was: group.name, to: name) }
        } else {
            guard let copies = sent[id] else { return .problem("Reload the page and try again.") }
            for one in copies {
                if let hidden { model.setHidden(hidden, channel: one) }
                if let name { model.rename(channel: one, to: name) }
            }
        }
        model.editorChanged()
        note = "Channels changed from your phone"
        return .json([:])
    }

    /// The editor changes the playlist of whoever is on the TV.
    private func barred(_ model: AppModel) -> WebReply? {
        guard model.account != nil else { return .problem("Sign in to your TV login first.") }
        guard !model.profile.kids else { return .problem("The TV is on a kids profile. Change the profile there first.") }
        return nil
    }

    private func login(_ fields: [String: Any], _ model: AppModel) async -> WebReply {
        func text(_ key: String) -> String { fields[key] as? String ?? "" }
        guard let account = Account.parse(server: text("server"), username: text("username"), password: text("password")) else {
            return .problem("Fill in the server, username and password, or just an M3U link.")
        }
        do { try await model.signIn(account, fromPhone: true) } catch { return .problem(error.localizedDescription) }
        return .json(await state(model))
    }

    /// Signs the profile on the TV in to its own server. Some of those hand out addresses that nobody wants to type with a remote.
    private func jellyfin(_ fields: [String: Any], _ model: AppModel) async -> WebReply {
        func text(_ key: String) -> String { fields[key] as? String ?? "" }
        guard model.ready || model.needsSetup else { return .problem("Sign in to your TV login first.") }
        let whose = model.profile
        guard !whose.kids else { return .problem("The TV is on a kids profile, which has no movies and shows. Change the profile there first.") }
        do {
            let server = try await JellyfinClient.find(text("server"), device: JellyfinHome.device, version: AppModel.version)
            let client = JellyfinHome.client(server.address)
            var name = text("username").trimmingCharacters(in: .whitespaces)
            if name.isEmpty {
                // Some addresses lead to a single user.
                let people = await client.people()
                guard people.count == 1 else { return .problem("Fill in your name on that server too.") }
                name = people[0].name
            }
            let login = try await client.signIn(name, text("password"), at: server)
            guard model.profile.id == whose.id, !model.profile.kids else { return .problem("The profile on the TV has changed. Try again.") }
            model.rearrange()
            model.signInJellyfin(login)
        } catch {
            testLog("Jellyfin: signing in from the phone didn't work, \(error.localizedDescription)")
            return .problem(error.localizedDescription)
        }
        note = "Signed in to Jellyfin"
        changes += 1
        return .json(await state(model))
    }

    /// Never holds the TV login or the Jellyfin one: only whether they are there.
    private func state(_ model: AppModel) async -> [String: Any] {
        let groups = model.account == nil ? [] : (try? await model.categories(.live)) ?? []
        return [
            "signedIn": model.ready, "live": model.account != nil, "setup": model.needsSetup, "most": Household.most, "pin": model.household.pin != nil,
            "person": model.profile.name, "kids": model.profile.kids, "jellyfin": model.jellyfin != nil,
            "groups": groups.map { ["id": $0.id, "name": $0.name, "likely": Household.looksForKids($0.name)] as [String: Any] },
            "profiles": model.household.profiles.map { p -> [String: Any] in
                ["id": p.id, "name": p.name, "color": p.color, "kids": p.kids, "photo": p.photo != nil, "stamp": p.stamp,
                 "groups": model.allowedGroups(of: p.id) as Any? ?? NSNull()]
            },
        ]
    }
}

/// The code to point a phone's camera at.
struct PhoneCode: View {
    var size: CGFloat = 300
    /// The page it leads to, if not the one for setting up.
    var page = ""
    @Environment(PhoneSetup.self) private var phone
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if let address = phone.address, let code = Self.draw(address + page) {
                Image(uiImage: code).interpolation(.none).resizable().aspectRatio(contentMode: .fit).padding(size * 0.07)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: size * 0.09, style: .continuous))
                    .accessibilityLabel("Code for setting up from your phone")
            } else if phone.failed {
                Text("Connect the Apple TV to your network to use your phone.")
                    .font(.system(size: 24)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            } else {
                ProgressView()
            }
        }
        .frame(width: size, height: size)
        .onAppear { phone.appear(model) }
        .onDisappear { phone.disappear() }
    }

    /// Costly to make, and the pages with a code redraw often.
    private static let pen = CIContext()

    static func draw(_ text: String) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let picture = filter.outputImage, let image = pen.createCGImage(picture, from: picture.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
