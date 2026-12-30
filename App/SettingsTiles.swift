import SwiftUI

/// The first page of Settings: nine tiles, and a search over everything behind them.
struct SettingsTiles: View {
    let focus: FocusState<SettingsView.Section?>.Binding
    @Binding var query: String
    let open: (SettingsView.Section) -> Void
    let find: (SettingsIndex.Entry) -> Void
    @Environment(AppModel.self) private var model
    @Environment(SportsModel.self) private var sports

    private static let across = 3
    private let all = SettingsView.Section.tiles

    var body: some View {
        VStack(spacing: asked ? 40 : 34) {
            ZStack {
                if !asked {
                    Text("Settings").font(.system(size: 60, weight: .heavy)).belowPill().frame(maxWidth: .infinity, alignment: .leading)
                }
                SettingsSearch(query: $query, large: asked).frame(width: asked ? 1240 : 900)
            }
            .frame(maxWidth: .infinity)
            .frame(height: asked ? 116 : 88)
            .focusSection()
            if asked { results.frame(width: 1240) } else { grid }
        }
    }

    private var asked: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    @ViewBuilder private var results: some View {
        let hits = SettingsIndex.find(query).filter { ($0.section != "community" || Community.isShown) && ($0.section != "tracking" || !TrackService.offered.isEmpty) && ($0.section != "sync" || Sync.isOffered) }
        VStack(alignment: .leading, spacing: 22) {
            Text(hits.isEmpty ? "No setting found" : hits.count == 1 ? "1 setting" : "\(hits.count) settings")
                .font(.system(size: 27, weight: .semibold)).foregroundStyle(Theme.secondary)
            if hits.isEmpty { Spacer() } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 14) {
                        ForEach(hits) { hit in PanelRow(title: hit.title, note: hit.place, value: value(hit.title)) { find(hit) } }
                    }
                    // Room for the highlight, which reaches past the rows.
                    .padding(.horizontal, 30)
                    .padding(.top, 10)
                    .padding(.bottom, 60)
                }
                .padding(.horizontal, -30)
                .tiledRows()
                .focusSection()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What a setting that was found is set to right now. Nil for those that aren't set to anything.
    private func value(_ title: String) -> String? {
        let p = model.preferences
        func on(_ yes: Bool) -> String { yes ? "On" : "Off" }
        switch title {
        case "Open on the last channel": return on(p.openLast)
        case "Pause and rewind live TV": return on(p.rewind)
        case "Start over and past shows": return on(p.catchUp)
        case "Past shows time correction": return SettingsView.offset(p.archiveShift)
        case "Start early": return p.recordEarly == 0 ? "On time" : "\(p.recordEarly) min"
        case "End late": return p.recordLate == 0 ? "On time" : "\(p.recordLate) min"
        case "Delete old recordings": return p.recordKeep == 0 ? "Never" : "After \(p.recordKeep) days"
        case "One entry per channel": return on(p.fold)
        case "Use all playlists as one": return on(p.together)
        case "Default playlist": return model.defaultAccount.map { model.title(of: $0) }
        case "Play the next episode": return on(p.autoplayNext)
        case "Big plays on the timeline": return on(p.rewind && p.bigPlays && !sports.hidesScores)
        case "Match the frame rate": return on(p.matchRate)
        case "True HDR and Dolby Vision": return on(p.hdr)
        case "Ask before leaving a movie or show": return on(p.askExit)
        case "Ask before leaving a pause": return on(p.rewind && p.askPause)
        case "Aspect ratio": return p.player.shape.name
        case "Smooth motion": return p.player.smoothing.name
        case "Lossless surround": return on(p.player.lossless)
        case "Atmos speakers": return p.player.speakers.name
        case "Pass-through": return on(p.player.passthrough)
        case "Upscaling": return on(p.player.upscale)
        case "Full Dolby Vision layer": return on(p.player.fullLayer)
        case "Look": return p.player.look.name
        case "Brightness": return PlayerSettings.step(p.player.brightness)
        case "Contrast": return PlayerSettings.step(p.player.contrast)
        case "Color": return PlayerSettings.step(p.player.color)
        case "Skip intros and recaps": return p.skipIntros.name
        case "Preferred audio language": return p.player.language.name
        case "Surround by default": return on(p.player.surround)
        case "Clearer voices": return p.player.voices.name
        case "Tone": return p.player.tone.name
        case "Volume boost": return p.player.loudness.name
        case "Volume leveling": return p.player.leveling.name
        case "Audio delay": return PlayerSettings.delay(p.player.soundDelay)
        case "Preferred subtitle language": return p.player.textLanguage == .automatic ? "Same as the sound" : p.player.textLanguage.name
        case "Subtitle size": return p.player.textSize.name
        case "Subtitle style": return p.player.textStyle.name
        case "Softer subtitles in HDR": return on(p.player.softText)
        case "Read subtitles aloud": return on(p.player.readAloud)
        case "Show what's playing": return on(p.player.showBadges)
        case "Sources first": return p.firstSharpness.isEmpty ? "Server's order" : p.firstSharpness
        case "HLS quality": return p.player.pieces.name
        case "Reconnect": return p.patience == 0 ? "Automatic" : "After \(p.patience) s"
        case "User-Agent": return p.agent.isEmpty ? "Default" : Agent.name(p.agent)
        case "Wait before a channel plays": return p.previewWait == 0 ? "Automatic" : String(format: "%g s", Double(p.previewWait) / 10)
        case "Engine for live channels": return p.engine.name
        case "Engine for movies and episodes": return p.filmEngine.name
        case "Buffer": return p.buffer.name
        case "Live stream format": return p.format.name
        case "Controls stay up for": return "\(p.controlsTime) seconds"
        case "Leaving a channel goes to": return p.toGuide ? "The guide" : "Where you were"
        case "Subtitles by default": return on(p.captions)
        case "Stop when nobody presses anything": return p.idleHours == 0 ? "Never" : "After \(p.idleHours) hours"
        case "Play channels as you highlight them": return on(p.preview)
        case "Sound for every channel": return on(p.preview && p.previewAllSound)
        case "Update TV guide": return p.guideRefresh.name
        case "Update playlists": return p.listRefresh.name
        case "Time offset": return SettingsView.offset(p.guideShift)
        case "Past shows": return GuideSpan.name(p.guidePast)
        case "Upcoming shows": return GuideSpan.name(p.guideAhead)
        case "Reminders change the channel": return on(p.remindSwitch)
        case "Hide all scores": return on(sports.hidesScores)
        case "Live scores in the player": return sports.hidesScores ? "Hidden" : p.scores.title
        case "Remind me": return p.remindSwitch || p.remindEarly == 0 ? "When it starts" : "\(p.remindEarly) minutes before"
        case "Show movies": return on(p.movies)
        case "Show TV shows": return on(p.series)
        case "Movies & TV layout": return p.titleLook.name
        case "Search in": return p.searchScope.name
        case "Order of the search results": return SearchPart.whole(p.searchOrder).map(\.name).joined(separator: ", ")
        case "Jellyfin": return model.jellyfin?.serverName ?? "Off"
        case "Auto play first source": return model.jellyfin?.catalogs == true ? on(!p.pickSource) : "Needs Jellyfin"
        case "Auto play previous source": return model.jellyfin?.catalogs == true ? on(p.previousSource) : "Needs Jellyfin"
        case "Trakt and Simkl": return model.tracker.summary(model.profile.id)
        case "Always ask who's watching": return on(p.askProfile)
        case "Start with": return p.startPage.name
        case "Accent color": return Accent.named(p.accent).name
        case "Accent fill or outline": return p.accentOutline ? "Outline" : "Fill"
        case "Thor's name in the menu": return p.nameLook.name
        case "24-hour clock": return on(p.fullClock)
        case "Animations": return on(p.animations)
        case "Changing pages": return p.pageMotion.name
        case "Moving the highlight": return p.highlightMotion.name
        case "Moving icons": return p.iconMotion.name
        case "Rainbow outline": return on(p.rainbow)
        case "Launch animation": return on(p.intro)
        case "Which launch animation": return p.launchLook.name
        case "Launch sound": return on(p.intro && p.introSound)
        case "Leagues in Sports": return p.leagueLook.name
        case "Player menu": return p.playerMenu.name
        case "Calendar layout": return p.calendarLook.name
        case "Sections in the guide": return p.guideSections.name
        case "Compact guide": return on(p.compactGuide)
        case "How the left menu opens and closes": return p.menuStyle.name
        case "Shield in the left menu": return p.shieldLook.name
        case "Games": return on(p.homeGames)
        case "Favorite channels": return on(p.homeFavorites)
        case "Recent channels": return on(p.homeRecent)
        case "Recorded shows": return on(p.homeRecordings)
        case "Order of the rows on Home": return HomePart.whole(p.homeOrder).prefix(3).map(\.name).joined(separator: ", ")
        case "Change every": return p.heroSeconds == 0 ? "Only by hand" : "\(p.heroSeconds) seconds"
        case "Games in the big picture": return on(p.heroGames)
        case "Artwork behind rows": return on(p.rowArt)
        case "Order of the left menu": return MenuPart.whole(p.menuOrder).prefix(3).map(\.name).joined(separator: ", ")
        case "Discover in the left menu": return on(!p.menuOff.contains(Page.discover.rawValue))
        case "Recordings in the left menu": return on(!p.menuOff.contains(Page.recordings.rawValue))
        case "Apple TV home screen row": return on(p.homeRow)
        case "Profiles": return model.profile.name
        case "Thor account": return on(model.sync.code != nil)
        case "Version": return AppModel.version
        default: return nil
        }
    }

    private var grid: some View {
        VStack(spacing: 24) {
            ForEach(Array(stride(from: 0, to: all.count, by: Self.across)), id: \.self) { first in
                HStack(spacing: 24) {
                    ForEach(all[first..<min(first + Self.across, all.count)], id: \.self) { one in
                        tile(one).entrance(1 + (all.firstIndex(of: one) ?? 0))
                    }
                }
            }
        }
        .focusSection()
    }

    /// Its name says what is behind it, so there is nothing else on it.
    private func tile(_ section: SettingsView.Section) -> some View {
        Button { open(section) } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Image(systemName: section.icon).font(.system(size: 56, weight: .semibold)).frame(height: 66)
                    Spacer(minLength: 0)
                    if section == .help, model.newVersion != nil { Circle().fill(Color.white).frame(width: 14, height: 14).accessibilityLabel("A new version is out") }
                    if section == .guide, model.recordings.isBusy { RecordingBadge() }
                }
                Spacer(minLength: 0)
                Text(section.name).font(.system(size: 38, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .buttonStyle(TileStyle())
        .focused(focus, equals: section)
        .accessibilityLabel(section.name)
    }
}

private struct TileStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Tile(configuration: configuration) }

    private struct Tile: View {
        let configuration: Configuration
        @Environment(\.isFocused) private var focused
        @Environment(\.motion) private var motion

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 34, style: .continuous)
            let glides = motion.highlight == .glide
            let filled = Theme.filled(focused) && !glides
            configuration.label
                .foregroundStyle(filled ? Theme.onAccent : Color.white)
                .padding(.horizontal, 38)
                .padding(.vertical, 34)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 262)
                .background(filled ? Theme.accent : Color(white: focused ? 0.14 : 0.086), in: shape)
                .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1).opacity(filled ? 0 : 1))
                .rainbow(focused && !glides, shape)
                .cardDress(focused, radius: 34)
                .shadow(color: .black.opacity(focused ? 0.6 : 0), radius: 22, y: 14)
                .modifier(CardMotion(focused: focused, pressed: configuration.isPressed, most: 1.045))
                .zIndex(focused ? 1 : 0)
        }
    }
}

/// Thor's Discord.
enum Community {
    /// It never runs out. Left empty, the code only says that there is no server yet.
    static let invite = "https://discord.gg/U7Mvg62ZtE"
    static var isOpen: Bool { !invite.isEmpty }
    /// Apple turns down apps with a page that isn't ready.
    @MainActor static var isShown: Bool { isOpen || !AppModel.isFromApple }
    static var code: String { isOpen ? invite : "Thor's Discord isn't open yet." }
}

/// Settings > Profiles and Help > Community: a card over the tiles.
struct CommunityCard: View {
    let close: () -> Void
    @Environment(AppModel.self) private var model
    @FocusState private var done: Bool

    var body: some View {
        HStack(spacing: 80) {
            VStack(alignment: .leading, spacing: 24) {
                // Discord's own logo goes here together with the invite.
                Image(systemName: "ellipsis.bubble").font(.system(size: 80, weight: .semibold))
                Text("Community").font(.system(size: 60, weight: .heavy))
                Text(Community.isOpen ? "Thor is on Discord. Get help, hear about new versions and say what Thor should do next."
                                      : "Thor is getting a Discord, for help, new versions and saying what Thor should do next.")
                    .font(.system(size: 29, weight: .medium)).foregroundStyle(.white.opacity(0.74))
                Text(Community.isOpen ? "Point your phone's camera at the code to join." : "This code will take you there once it's open.")
                    .font(.system(size: 29, weight: .semibold))
                Button("Done", action: close).buttonStyle(PillStyle(primary: true)).focused($done).padding(.top, 14)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let code = PhoneCode.draw(Community.code) {
                Image(uiImage: code).interpolation(.none).resizable().aspectRatio(contentMode: .fit)
                    .padding(36)
                    .frame(width: 540, height: 540)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 40, style: .continuous))
                    .accessibilityLabel("Code for Thor's Discord")
            }
        }
        .padding(.horizontal, 80)
        .frame(width: 1320, height: 780)
        .background(Color(white: 0.09).opacity(0.85), in: RoundedRectangle(cornerRadius: 56, style: .continuous))
        .glassPanel(radius: 56)
        .focusSection()
        .onAppear { done = true }
        .onChange(of: model.entries) { _, _ in done = true }
        .task {
            // The tiles have to give up the highlight first.
            try? await Task.sleep(for: .milliseconds(60))
            done = true
        }
    }
}
