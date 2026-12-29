import SwiftUI

/// The first start. The shield from the launch animation stays and leads through it: it holds the code for the phone, its rim lights up
/// with what was added, and at the end its middle opens into Thor.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(PhoneSetup.self) private var phone
    @Environment(\.moves) private var moves
    @State private var stage = Stage.welcome
    /// How far each half of the rim is lit, from 0 to 1.
    @State private var liveLit = 0.0
    @State private var jellyLit = 0.0
    @State private var liveFacts: [String] = []
    @State private var jellyFacts: [String] = []
    @State private var trouble: [String] = []
    /// Everything has loaded.
    @State private var complete = false
    @State private var busy = false
    /// Counts what was added, and the times it was all loaded. An answer to an earlier time is too late.
    @State private var asked = 0
    @State private var turn = 0
    @FocusState private var focus: Spot?

    private enum Stage { case welcome, add, live, jellyfin, connecting, people, leaving }
    private enum Spot: Hashable { case start, live, jellyfin, go, skip, watch }

    private static let blue = Color(red: 0.4, green: 0.71, blue: 1), amber = Color(red: 1, green: 0.67, blue: 0.16)

    private var hasLive: Bool { model.account != nil }
    private var hasJelly: Bool { model.jellyfin != nil }

    var body: some View {
        ZStack {
            Color.black
            RadialGradient(colors: [Color(red: 0.15, green: 0.18, blue: 0.22), .clear], center: .center, startRadius: 0, endRadius: 820)
                .frame(width: 1640, height: 1640)
                .position(place)
                .opacity(stage == .leaving ? 0 : 1)
            shield
            page
        }
        .frame(width: 1920, height: 1080)
        .ignoresSafeArea()
        .animation(moves ? Animation.spring(response: 0.75, dampingFraction: 0.82) : nil, value: stage)
        .onAppear {
            model.welcoming = true
            // Kept up from one step to the next, or the page on the phone would stop halfway.
            phone.appear(model)
            // Something went in before, but this was never finished.
            if model.ready { stage = .add }
            land()
        }
        .onDisappear { phone.disappear() }
        // Behind the launch animation nothing can be highlighted.
        .onChange(of: model.opening) { _, on in if !on { land() } }
        .onChange(of: stage) { _, _ in land() }
        // Typed here or sent from the phone.
        .onChange(of: "\(model.account?.id ?? "")|\(model.jellyfin?.mark ?? "")") { _, _ in added() }
        .task(id: "\(stage == .connecting)|\(asked)") { if stage == .connecting { await connect() } }
        .onExitCommand(perform: back)
    }

    private var back: (() -> Void)? {
        switch stage {
        case .welcome: return nil
        case .add: return { stage = .welcome }
        case .live, .jellyfin, .connecting, .people: return { stage = .add }
        case .leaving: return {}
        }
    }

    // MARK: The shield

    private var place: CGPoint {
        switch stage {
        case .welcome: return CGPoint(x: 960, y: 310)
        case .add: return CGPoint(x: 960, y: 480)
        case .live, .jellyfin: return CGPoint(x: 440, y: 500)
        case .connecting: return CGPoint(x: 960, y: 420)
        case .people: return CGPoint(x: 960, y: 250)
        case .leaving: return CGPoint(x: 960, y: 540)
        }
    }

    /// Its width on screen.
    private var width: CGFloat {
        switch stage {
        case .welcome: return 500
        case .add: return 380
        case .live, .jellyfin: return 700
        case .connecting: return 620
        case .people: return 320
        case .leaving: return Self.full * LaunchAnimation.bareScale
        }
    }

    /// As wide as in the launch animation, which takes over from here.
    private static let full: CGFloat = 574
    private var asks: Bool { stage == .live || stage == .jellyfin }

    private var shield: some View {
        ZStack {
            ZStack {
                Image("LaunchShield").resizable()
                    .frame(width: Self.full, height: Self.full)
                    // It rolls to the side, and back again.
                    .rotationEffect(.degrees(asks ? -360 : 0))
                if hasLive || hasJelly { rim.opacity(stage == .leaving || asks ? 0 : 1) }
            }
            .scaleEffect(width / Self.full)
            if asks {
                PhoneCode(size: 290)
                    .shadow(color: .black.opacity(0.5), radius: 30, y: 12)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            }
        }
        .position(place)
        .accessibilityHidden(!asks)
    }

    /// Blue on the left for live TV, amber on the right for Jellyfin. One alone gets all of it.
    private var rim: some View {
        let both = hasLive && hasJelly
        return ZStack {
            if hasLive { arc(Self.blue, liveLit, both ? 0.5 : 1).scaleEffect(x: -1) }
            if hasJelly { arc(Self.amber, jellyLit, both ? 0.5 : 1) }
            // Goes out from it once, when everything is there.
            Circle().stroke(Color.white, lineWidth: 5)
                .scaleEffect(complete ? 1.7 : 1)
                .opacity(complete ? 0 : 0.35)
                .animation(moves ? Animation.easeOut(duration: 1.1) : nil, value: complete)
        }
        .frame(width: Self.full + 20, height: Self.full + 20)
    }

    private func arc(_ color: Color, _ lit: Double, _ share: Double) -> some View {
        Circle().trim(from: 0, to: lit * share)
            .stroke(color, style: StrokeStyle(lineWidth: 13, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .shadow(color: color.opacity(0.8), radius: 18)
    }

    // MARK: Pages

    @ViewBuilder private var page: some View {
        Group {
            switch stage {
            case .welcome: welcome
            case .add: add
            case .live: form { LoginForm { if stage == .live { added() } } }
            case .jellyfin:
                form {
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 10) { JellyfinRows(first: true) }.padding(34)
                    }
                    .frame(width: 860, height: 860)
                }
            case .connecting: connecting
            case .people: people
            case .leaving: Color.clear
            }
        }
        .transition(.opacity)
    }

    private var welcome: some View {
        VStack(spacing: 26) {
            Text("Sit down. Press play.").font(.system(size: 92, weight: .bold))
            Text("Your live TV, sports and movies in one place.").font(.system(size: 34)).foregroundStyle(Theme.secondary)
            HStack(spacing: 30) {
                Button("Set up Thor") { stage = .add }.buttonStyle(PillStyle(primary: true)).focused($focus, equals: .start)
                Button(busy ? "One moment" : "Look around with the demo", action: demo).buttonStyle(PillStyle())
            }
            .padding(.top, 24)
            .focusSection()
            if let first = trouble.first { warning(first) }
        }
        .padding(.top, 590)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var add: some View {
        ZStack(alignment: .top) {
            Text("What do you want to add?").font(.system(size: 66, weight: .bold)).padding(.top, 96)
            HStack(spacing: 460) {
                Button { stage = .live } label: {
                    Choice(icon: "tv", title: "Live TV and sports", text: "Channels from your TV provider, with an Xtream login or an M3U link.", added: hasLive, light: Self.blue)
                }
                .buttonStyle(UnseenStyle())
                .focused($focus, equals: .live)
                Button { stage = .jellyfin } label: {
                    Choice(icon: "film", title: "Movies and TV shows", text: "From your own Jellyfin server, with your place in everything you watch.", added: hasJelly, light: Self.amber)
                }
                .buttonStyle(UnseenStyle())
                .focused($focus, equals: .jellyfin)
            }
            .focusSection()
            .padding(.top, 280)
            VStack(spacing: 34) {
                Text(hint).font(.system(size: 29)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center).frame(width: 1300, height: 76)
                if let next {
                    Button(next) { stage = .connecting }.buttonStyle(PillStyle(primary: true)).focused($focus, equals: .go).focusSection()
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 752)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var hint: String {
        switch (hasLive, hasJelly) {
        case (false, false): return "No Jellyfin server? You can still watch the movies and TV shows that your TV provider has. Thor uses those instead."
        case (true, false): return "Without Jellyfin, you still get the movies and TV shows that your TV provider has. You can add a server later in Settings."
        case (false, true): return "Without a TV provider there are no channels, only your movies and TV shows. You can add one later in Settings."
        case (true, true): return "Both are in."
        }
    }

    private var next: String? {
        switch (hasLive, hasJelly) {
        case (false, false): return nil
        case (true, false): return "Continue without Jellyfin"
        case (false, true): return "Continue without live TV"
        case (true, true): return "Continue"
        }
    }

    private func form<Box: View>(@ViewBuilder _ box: () -> Box) -> some View {
        ZStack {
            VStack(spacing: 10) {
                Text("Easier on your phone").font(.system(size: 32, weight: .semibold))
                Text(phone.note ?? "Scan the code and paste your logins there. Use the same Wi-Fi.").font(.system(size: 25)).foregroundStyle(Theme.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(width: 720)
            .position(x: 440, y: 935)
            box().frame(width: 860).position(x: 1380, y: 540)
        }
    }

    private var connecting: some View {
        ZStack {
            if hasLive { side(liveFacts, "Live TV", .trailing).position(x: 340, y: 420) }
            if hasJelly { side(jellyFacts, "Jellyfin", .leading).position(x: 1580, y: 420) }
            VStack(spacing: 22) {
                Text(headline).font(.system(size: 58, weight: .bold))
                ForEach(trouble, id: \.self) { warning($0) }
                Button(complete ? "Continue" : "Continue while it loads") { stage = .people }
                    .buttonStyle(PillStyle(primary: true)).focused($focus, equals: .skip)
                    .padding(.top, 10)
            }
            .frame(width: 1500, alignment: .top)
            .position(x: 960, y: 900)
        }
    }

    private var headline: String {
        if complete { return !trouble.isEmpty ? "Signed in" : hasLive && hasJelly ? "All connected" : hasLive ? "Your TV is ready" : "Your movies are ready" }
        return hasLive && hasJelly ? "Bringing it all in" : hasLive ? "Getting your channels" : "Getting your movies and TV shows"
    }

    private func side(_ facts: [String], _ name: String, _ edge: HorizontalAlignment) -> some View {
        VStack(alignment: edge, spacing: 10) {
            Text(facts.isEmpty ? name : "\(name) is in").font(.system(size: 42, weight: .bold))
            ForEach(facts.isEmpty ? ["Loading"] : facts, id: \.self) { Text($0).font(.system(size: 29)).foregroundStyle(Theme.secondary).monospacedDigit() }
        }
        .lineLimit(1)
        .frame(width: 480, alignment: Alignment(horizontal: edge, vertical: .center))
        .animation(moves ? Theme.spring : nil, value: facts)
    }

    private var people: some View {
        VStack(spacing: 44) {
            Text("Who's watching?").font(.system(size: 66, weight: .bold))
            HStack(alignment: .top, spacing: 60) {
                ForEach(Array(model.household.profiles.enumerated()), id: \.element.id) { i, profile in
                    VStack(spacing: 20) {
                        Face(profile: profile, size: 170)
                        Text(profile.name).font(.system(size: 29, weight: .semibold)).lineLimit(1).frame(width: 200)
                    }
                    .arrive(after: 0.1 + 0.08 * Double(i), rise: 40)
                }
            }
            Text("Everyone gets their own favorites, and kids only see what you allow.").font(.system(size: 27)).foregroundStyle(Theme.secondary)
            HStack(spacing: 30) {
                Button("Start watching", action: leave).buttonStyle(PillStyle(primary: true)).focused($focus, equals: .watch)
                Button { model.settingUp = true } label: { Label("Add or change profiles", systemImage: "iphone") }.buttonStyle(PillStyle())
            }
            .focusSection()
        }
        .padding(.top, 450)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func warning(_ text: String) -> some View {
        Text(text).font(.system(size: 25)).foregroundStyle(Color(red: 1, green: 0.55, blue: 0.5)).multilineTextAlignment(.center)
    }

    // MARK: Going on

    /// Something was added, or taken out again.
    private func added() {
        guard stage != .leaving else { return }
        // The demo needs nothing else.
        if model.isDemo { leave(); return }
        withAnimation(moves ? Animation.easeOut(duration: 0.9) : nil) {
            liveLit = hasLive ? 1 : 0
            jellyLit = hasJelly ? 1 : 0
        }
        complete = false
        // The phone can add the second one at any time, and then it all loads again.
        asked += 1
        stage = hasLive && hasJelly ? .connecting : .add
    }

    private func demo() {
        guard !busy, let account = Account.parse(server: "demo", username: "", password: "") else { return }
        busy = true
        trouble = []
        Task {
            // Signing in sets off added().
            do { try await model.signIn(account) } catch { trouble = [error.localizedDescription] }
            busy = false
        }
    }

    /// Loads what was added, which the pages then have at once. Whoever doesn't want to wait goes on.
    private func connect() async {
        complete = false
        trouble = []
        liveFacts = []
        jellyFacts = []
        turn += 1
        liveLit = hasLive ? 0.06 : 0
        jellyLit = hasJelly ? 0.06 : 0
        try? await Task.sleep(for: .milliseconds(60))
        guard !Task.isCancelled else { return }
        // Nobody can say how long it takes, so the light slows down on the way.
        withAnimation(moves ? Animation.easeOut(duration: 14) : nil) {
            if hasLive { liveLit = 0.85 }
            if hasJelly { jellyLit = 0.85 }
        }
        // They go on when the page does, so that whoever skips ahead gets everything too.
        let now = turn, live = Task { await connectLive(now) }, jelly = Task { await connectJelly(now) }
        await live.value
        await jelly.value
        guard !Task.isCancelled, stage == .connecting else { return }
        complete = true
        // Trouble is there to be read.
        guard trouble.isEmpty else { return }
        try? await Task.sleep(for: .seconds(2.4))
        if !Task.isCancelled, stage == .connecting { stage = .people }
    }

    private func connectLive(_ now: Int) async {
        guard hasLive else { return }
        do {
            let count = try await model.channels(nil).count
            guard now == turn else { return }
            var facts = ["\(count.formatted()) channels"]
            if !hasJelly {
                // The page before has promised the provider's own movies.
                let movies = (try? await model.categories(.movies)) ?? [], series = (try? await model.categories(.series)) ?? []
                guard now == turn, !hasJelly else { return }
                if !movies.isEmpty || !series.isEmpty {
                    model.setPreferences { $0.movies = !movies.isEmpty; $0.series = !series.isEmpty }
                    facts.append(movies.isEmpty ? "TV shows too" : series.isEmpty ? "Movies too" : "Movies and TV shows too")
                }
            }
            liveFacts = facts
            withAnimation(moves ? Animation.easeOut(duration: 0.6) : nil) { liveLit = 1 }
        } catch { if now == turn { trouble.append("Channels: \(error.localizedDescription)") } }
    }

    private func connectJelly(_ now: Int) async {
        guard hasJelly else { return }
        do {
            let shelf = try await model.jelly.lists()
            guard now == turn else { return }
            let movies = shelf.titles[.movies]?.count ?? 0, shows = shelf.titles[.series]?.count ?? 0
            jellyFacts = ["\(movies.formatted()) movies", "\(shows.formatted()) TV shows"]
            withAnimation(moves ? Animation.easeOut(duration: 0.6) : nil) { jellyLit = 1 }
        } catch { if now == turn { trouble.append("Jellyfin: \(error.localizedDescription)") } }
    }

    /// The shield goes to the middle first, where the launch animation takes over.
    private func leave() {
        guard stage != .leaving, model.ready else { return }
        guard moves else { model.finishSetup(still: true); return }
        stage = .leaving
        Task {
            try? await Task.sleep(for: .seconds(0.95))
            model.finishSetup(still: false)
        }
    }

    /// The highlight can only go to what is on screen, and that takes a moment.
    private func land() {
        let now = stage, spot: Spot
        switch now {
        case .welcome: spot = .start
        case .add: spot = hasLive == hasJelly ? (hasLive ? .go : .live) : hasLive ? .jellyfin : .live
        case .connecting: spot = .skip
        case .people: spot = .watch
        case .live, .jellyfin, .leaving: return
        }
        Task {
            for (i, wait) in [60, 200, 300, 300].enumerated() {
                try? await Task.sleep(for: .milliseconds(wait))
                guard stage == now, i == 0 || focus == nil else { return }
                focus = spot
            }
        }
    }
}

/// One of the two things to add.
private struct Choice: View {
    let icon: String
    let title: String
    let text: String
    let added: Bool
    let light: Color
    @Environment(\.isFocused) private var focused

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.panelRadius, style: .continuous), filled = Theme.filled(focused)
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: icon).font(.system(size: 56, weight: .medium))
                Spacer()
                if added {
                    Label("Added", systemImage: "checkmark.circle.fill").font(.system(size: 27, weight: .semibold))
                        .foregroundStyle(filled ? Theme.onAccent : light)
                }
            }
            .frame(height: 70)
            Text(title).font(.system(size: 42, weight: .bold))
            Text(text).font(.system(size: 27)).opacity(0.72)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(filled ? Theme.onAccent : Color.white)
        .padding(42)
        .frame(width: 540, height: 400, alignment: .leading)
        .background(filled ? Theme.accent : Color.white.opacity(0.1), in: shape)
        .rainbow(focused, shape)
        .scaleEffect(focused ? 1.04 : 1)
        .shadow(color: .black.opacity(focused ? 0.45 : 0), radius: 24, y: 14)
        .animation(Theme.lift, value: focused)
    }
}
