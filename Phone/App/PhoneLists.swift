import SwiftUI

struct PhoneGroups: View {
    let account: Account
    let signOut: () -> Void
    @State private var groups: [Category]?
    @State private var problem: String?
    @State private var search = ""

    var body: some View {
        NavigationStack {
            List((groups ?? []).filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { group in
                NavigationLink(group.name) { PhoneChannels(account: account, group: group) }
            }
            .searchable(text: $search)
            .overlay {
                if let problem { ContentUnavailableView(problem, systemImage: "wifi.slash") } else if groups == nil { ProgressView() }
            }
            .navigationTitle("Live TV")
            .toolbar { Button("Sign Out", action: signOut) }
            .refreshable { await load() }
            .task { if groups == nil { await load() } }
        }
    }

    private func load() async {
        do {
            groups = try await account.provider.categories(.live)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }
}

struct PhoneChannels: View {
    let account: Account
    let group: Category
    @State private var channels: [Playable]?
    @State private var problem: String?
    @State private var search = ""
    @State private var watching: Playable?

    var body: some View {
        List((channels ?? []).filter { search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) }) { channel in
            Button {
                watching = channel
            } label: {
                HStack(spacing: 12) {
                    AsyncImage(url: channel.art.flatMap(URL.init)) { $0.resizable().scaledToFit() } placeholder: { Image(systemName: "tv") }
                        .frame(width: 44, height: 32)
                    Text(channel.title).lineLimit(2)
                }
            }
            .foregroundStyle(.white)
        }
        .searchable(text: $search)
        .overlay {
            if let problem { ContentUnavailableView(problem, systemImage: "wifi.slash") } else if channels == nil { ProgressView() }
        }
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $watching) { PhoneWatch(account: account, channel: $0) }
        .task {
            guard channels == nil else { return }
            do { channels = try await account.provider.channels(category: group.id) } catch { problem = error.localizedDescription }
        }
    }
}
