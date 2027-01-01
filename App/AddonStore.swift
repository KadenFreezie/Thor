import Foundation
import Observation

/// The add-ons each profile has added. Their addresses can hold keys, so they live in the keychain and nowhere else:
/// not in backups, not in sync, not in the log.
@MainActor @Observable
final class AddonStore {
    private var byProfile: [String: [InstalledAddon]] = Demo.isOn ? [:] : Vault.load([String: [InstalledAddon]].self, "addons") ?? [:]
    /// Keeps nothing on disk.
    @ObservationIgnored private let web = URLSession(configuration: .ephemeral)

    /// An add-on's page about itself is some kilobytes. Far more is something else.
    private static let most = 2_000_000

    func list(for profile: String) -> [InstalledAddon] { byProfile[profile] ?? [] }

    /// Nil when it worked, or what to tell the viewer. The same address again reads the add-on anew.
    func add(_ typed: String, for profile: String) async -> String? {
        guard let address = AddonAddress.clean(typed), let page = AddonAddress.manifest(address) else { return "That isn't a link." }
        guard let (data, answer) = try? await web.data(for: URLRequest(url: page, timeoutInterval: 20)),
              (answer as? HTTPURLResponse)?.statusCode == 200 else { return "Nothing answered there. Check the link and try again." }
        guard data.count <= Self.most, let manifest = AddonManifest.read(data) else { return "That link doesn't lead to an add-on." }
        guard !manifest.needsSetup else { return "“\(manifest.name)” has to be set up on its web page first. Do that on your phone, then add the link it gives you." }
        var all = list(for: profile)
        all.add(InstalledAddon(address: address, page: data, on: all.first { $0.address == address }?.on ?? true))
        keep(all, for: profile)
        testLog("Add-on added, \(all.count) in all")
        return nil
    }

    func toggle(_ id: String, for profile: String) {
        var all = list(for: profile)
        guard let place = all.firstIndex(where: { $0.id == id }) else { return }
        all[place].on.toggle()
        keep(all, for: profile)
    }

    func move(_ id: String, by step: Int, for profile: String) {
        var all = list(for: profile)
        all.move(id, by: step)
        keep(all, for: profile)
    }

    func remove(_ id: String, for profile: String) { keep(list(for: profile).filter { $0.id != id }, for: profile) }

    /// The profile is gone.
    func forget(_ profile: String) { keep([], for: profile) }

    private func keep(_ all: [InstalledAddon], for profile: String) {
        byProfile[profile] = all.isEmpty ? nil : all
        if !Demo.isOn { Vault.save(byProfile.isEmpty ? nil : byProfile, "addons") }
    }
}
