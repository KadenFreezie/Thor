import SwiftUI

/// What the Apple TV app does with its Jellyfin server.
extension AppModel {
    /// The server in use, if this profile has one.
    var jellyfin: JellyfinLogin? { jelly.login }
    /// Changes with whose movies and shows are on the page.
    var titleSource: String { jelly.links[household.activeID]?.mark ?? lineup }
    /// The server's catalogs each stand for something, such as what is popular, so they get a row of their own.
    var titlesByGroup: Bool { jellyfin?.catalogs == true }

    // MARK: Signing in

    func signInJellyfin(_ login: JellyfinLogin) {
        jelly.keep(login, for: profile.id)
        jelly.attach(login)
        // Nobody signs in to this and wants to see nothing of it.
        if !preferences.movies || !preferences.series { setPreferences { $0.movies = true; $0.series = true } }
        titlesMoved()
        testLog("Jellyfin: signed in, \(login.catalogs ? "catalogs" : "libraries")")
    }

    func signOutJellyfin() {
        let client = jelly.client
        jelly.keep(nil, for: profile.id)
        jelly.attach(nil)
        titlesMoved()
        Task { await client?.signOut() }
    }

    /// After a start, a change of profile, or a profile that is gone.
    func attachJellyfin() {
        jelly.changed = { [weak self] in self?.titlesMoved() }
        jelly.wantsPrevious = { [weak self] in self?.preferences.previousSource == true }
        jelly.wantsSharpness = { [weak self] in self?.preferences.firstSharpness ?? "" }
        jelly.attach(profile.kids || Demo.isOn ? nil : jelly.links[profile.id])
    }

    // MARK: Sources

    /// Whether the list of sources comes before this plays. Only for servers that go looking for them: a file at home is just played.
    func asksSource(_ item: Playable) -> Bool {
        item.remote != nil && jellyfin?.catalogs == true && preferences.pickSource && !(preferences.previousSource && jelly.remembers(item))
    }

    /// Opens the list of sources, also from the player, whose place then goes along.
    func chooseSource(_ queue: [Playable], at index: Int, from seconds: Int? = nil) {
        guard queue.indices.contains(index) else { return }
        playing = PlayRequest(queue: queue, index: index, startAt: seconds ?? resumeSeconds(queue[index]), choosing: true)
    }

    // MARK: What the pages show

    /// Channels, movies and shows with a heart.
    var favourites: [Playable] { jellyfin == nil ? library.favourites : library.favourites.filter(\.isLive) + jelly.own.favourites }

    var resumePoints: [ResumePoint] {
        jellyfin == nil ? library.resume : jelly.own.resume + library.resume.filter { $0.item.isRecording || $0.item.past != nil }
    }

    /// Everything that was finished or started, by title.
    var seenTitles: Set<String> { jellyfin == nil ? library.seen : jelly.own.seen.union(jelly.played).union(jelly.history) }

    func resumePoint(_ item: Playable) -> ResumePoint? { item.remote == nil ? library.resume.first { $0.id == item.id && $0.seconds > 0 } : jelly.point(item) }
    func resumeSeconds(_ item: Playable) -> Int? { resumePoint(item)?.seconds }

    /// From its genre, its category, what a list says about it, or the server.
    func isAnime(_ title: Title) -> Bool {
        let genre: String?
        switch title {
        case .movie(let m): genre = m.genre
        case .series(let s): genre = s.genre
        }
        return Anime.names(genre) || titleStore.anime.contains(title.id) || lists.anime.contains(title.id) || jelly.anime.contains(title.id)
    }

    /// What is known about a title without asking for it.
    func glance(_ title: Title) -> TitleGlance? { title.remote == nil ? nil : jelly.glance(title) }

    /// Looks on the Jellyfin server. Without one there is nothing beyond the lists.
    func searchTitles(_ words: String) async -> [Title] {
        guard jellyfin != nil, words.count > 1 else { return [] }
        return (try? await jelly.search(words, movies: shows(.movie), series: shows(.series))) ?? []
    }
}
