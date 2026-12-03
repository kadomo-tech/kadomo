#if canImport(KadomoOmarchy)
import AppKit
import KadomoMenuCore
import KadomoOmarchy

/// Omarchy themes in the launcher. Installed ones are listed in Appearance ›
/// Themes beside Kadomo's own; Appearance › Import Omarchy Themes adds them
/// (one at a time or all at once) and Appearance › Uninstall Custom Themes removes
/// them. Everything here goes through `OmarchyThemeService`;
/// the launcher sees only `ExternalThemeProvider`. Network, Git, and file work
/// runs off the main thread; menus and previews come from memory.
final class OmarchyIntegration: ExternalThemeProvider {
    let id = ThemeProviderID.omarchy
    var onChange: (() -> Void)?
    var notify: ((String, Bool) -> Void)?
    var activate: ((String) -> String?)?
    var themeGeneration: (() -> Int)?
    var kadomoThemeNames: (() -> Set<String>)?

    static let root = OmarchyCategory.root
    static let official = OmarchyCategory.official
    static let community = OmarchyCategory.community
    static let git = OmarchyCategory.git
    static let uninstall = OmarchyCategory.uninstall

    private let service = OmarchyThemeService()
    private var records: [OmarchyThemeRecord] = []
    private var problems: [String] = []
    private var cache = OmarchyCatalogCache()
    private var loaded = false
    /// Install, update, removal, and catalog work runs one job at a time, in
    /// the order it was asked for. The running job and what it says now:
    private var running: (key: String, message: String)?
    private var queued: [Job] = []
    private var catalogErrors: [String: String] = [:]
    /// Preview themes by item id (nil: that item has no usable palette).
    private var previews: [String: Theme?] = [:]

    // MARK: Lifecycle

    func start() {
        let service = self.service
        Task.detached(priority: .utility) {
            service.library.clearStaging()
            service.library.revalidateOutdated()
            let (records, problems) = service.library.records()
            let cache = service.loadCache()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.loaded = true
                self.cache = cache
                self.setRecords(records, problems)
            }
        }
    }

    private func setRecords(_ records: [OmarchyThemeRecord], _ problems: [String]) {
        self.records = records
        self.problems = problems
        previews = [:]
        onChange?()
    }

    private func record(_ id: String) -> OmarchyThemeRecord? {
        records.first { $0.id == id }
    }

    // MARK: Themes

    func theme(for themeID: String, base: Theme) -> Result<Theme, ExternalThemeError> {
        // Before the library has loaded (at startup) this reads one metadata file.
        let appearance: Result<ThemeAppearance, ExternalThemeError> =
            loaded ? (record(themeID).map { .success($0.appearance) } ?? .failure(ExternalThemeError("it is not installed")))
                   : service.appearance(id: themeID)
        return appearance.map { $0.theme(id: "omarchy:\(themeID)", base: base) }
    }

    func desktopTheme(for themeID: String) -> (folder: String, name: String, label: String)? {
        guard let rec = record(themeID) ?? service.library.record(id: themeID) else { return nil }
        return (service.library.themeDirectory(rec.slug), "omarchy-" + rec.slug, rec.name)
    }

    func completeForDesktop(_ themeID: String) {
        guard let rec = record(themeID), (rec.files ?? 1) < OmarchyLibrary.filesVersion, rec.source.kind != .local, !isQueued("update") else { return }
        update([themeID], message: "Fetching \(rec.name)'s wallpapers…")
    }

    func previewTheme(forItem itemID: String, base: Theme) -> Theme? {
        if let cached = previews[itemID] { return cached }
        var theme: Theme?
        if let id = installedID(forItem: itemID), let rec = record(id) {
            theme = rec.appearance.theme(id: "preview:\(id)", base: base)
        } else if let entry = catalogEntry(forItem: itemID), !entry.colors.isEmpty {
            let palette = OmarchyAdapter.palette(fromCatalogColors: entry.colors)
            theme = (try? OmarchyAdapter.normalize(name: entry.name, palette: palette))?.theme(id: "preview:\(entry.slug)", base: base)
        }
        previews[itemID] = theme
        return theme
    }

    /// The installed theme a row stands for, if it is installed.
    private func installedID(forItem itemID: String) -> String? {
        if itemID.hasPrefix("omarchy-theme:") { return String(itemID.dropFirst("omarchy-theme:".count)) }
        if itemID.hasPrefix("omarchy-official:") { return "official:" + itemID.dropFirst("omarchy-official:".count) }
        if itemID.hasPrefix("omarchy-community:"), let entry = catalogEntry(forItem: itemID) { return installID(entry) }
        return nil
    }

    private func catalogEntry(forItem itemID: String) -> OmarchyCommunityTheme? {
        let themes = cache.community?.themes ?? []
        if itemID.hasPrefix("omarchy-community:") {
            let slug = itemID.dropFirst("omarchy-community:".count)
            return themes.first { $0.slug == slug }
        }
        if itemID.hasPrefix("omarchy-official:") {
            let name = itemID.dropFirst("omarchy-official:".count)
            return themes.first { $0.builtin && $0.slug == name }
        }
        return nil
    }

    /// The Omarchy release a retired official theme comes from, per the catalog.
    private func retiredRelease(_ name: String) -> String? {
        cache.community?.themes.first { $0.builtin && $0.slug == name }.flatMap { service.officialRelease(of: $0) }
    }

    /// The id a catalog entry gets once installed.
    private func installID(_ entry: OmarchyCommunityTheme) -> String? {
        if entry.builtin { return "official:" + entry.slug }
        guard let loc = try? OmarchyGitLocation.parse(entry.repository) else { return nil }
        return OmarchySource(kind: .git, location: loc.repository, ref: loc.ref, subpath: loc.subpath).themeID
    }

    // MARK: Menu

    /// Official theme names ("Tokyo Night"), for telling community themes with the same name apart.
    private var officialNames: Set<String> {
        var names = Set((cache.official?.themes ?? []).map(OmarchyNames.display))
        for rec in records where rec.source.kind == .official { names.insert(rec.name) }
        return names
    }

    /// The title an installed theme has in the launcher: "Omarchy Nord", "Omarchy Nord (Community)".
    private func title(_ rec: OmarchyThemeRecord, _ official: Set<String>) -> String {
        OmarchyNames.menuTitle(rec.name, official: rec.source.kind == .official, officialNames: official)
    }

    /// Official themes Omarchy still ships, then the ones it dropped that the
    /// community catalog names a release for: (slug, title, release if retired).
    private func officialEntries() -> [(slug: String, title: String, release: String?)] {
        guard let official = cache.official else { return [] }
        var out = official.themes.map { (slug: $0, title: OmarchyNames.display($0), release: String?.none) }
        let current = Set(official.themes)
        for entry in cache.community?.themes ?? [] where entry.builtin && !current.contains(entry.slug) {
            guard let release = service.officialRelease(of: entry) else { continue }
            out.append((entry.slug, entry.name, release))
        }
        return out
    }

    /// Kadomo themes that share a name with an official Omarchy theme but are
    /// Kadomo's own (White is Braun-style, not Omarchy's White), so they do not count as included.
    private static let kadomoOriginals: Set<String> = ["white"]

    /// Official Omarchy themes Kadomo ships its own copy of, by slug.
    private var includedOfficial: Set<String> { (kadomoThemeNames?() ?? []).subtracting(Self.kadomoOriginals) }

    /// What Import All Official Themes installs: not installed yet, and not one Kadomo already includes.
    private func officialToImport() -> [(slug: String, title: String, release: String?)] {
        let installed = Set(records.map(\.id)), included = includedOfficial
        return officialEntries().filter { !installed.contains("official:" + $0.slug) && !included.contains($0.slug) }
    }

    /// What Import All Community Themes installs: the catalog's own themes, not installed yet.
    private func communityToImport() -> [OmarchyCommunityTheme] {
        let installed = Set(records.map(\.id))
        return (cache.community?.themes ?? []).filter { e in !e.builtin && !(installID(e).map(installed.contains) ?? false) }
    }

    func items(activeThemeID: String?) -> [Item] {
        let root = Self.root
        let working = running == nil ? nil : "Working…"
        let catalogs = cache.official != nil || cache.community != nil
        var items: [Item] = [
            Item(id: root, title: "Import Omarchy Themes", subtitle: "Official and community themes from Omarchy", kind: .category,
                 parent: Categories.appearance, icon: .symbol("arrow.down.circle"),
                 keywords: ["omarchy", "import", "download", "install", "themes", "community"], hint: working, order: 20, source: "omarchy"),
            Item(id: Self.official, title: "Official Themes", subtitle: "From github.com/omacom/omarchy", kind: .category, parent: root,
                 icon: .symbol("star"), keywords: ["omarchy", "official", "browse"], order: 3, source: "omarchy"),
            Item(id: Self.community, title: "Community Themes", subtitle: "From omarchytheme.com", kind: .category, parent: root,
                 icon: .symbol("person.3"), keywords: ["omarchy", "community", "browse", "gallery"], order: 4, source: "omarchy"),
            Item(id: Self.git, title: "Install from Git", subtitle: "Type or paste a theme repository's https:// URL", kind: .category,
                 parent: root, icon: .symbol("link"), keywords: ["omarchy", "install", "github", "url", "repository"], order: 5,
                 source: "omarchy", takesInput: true),
            Item(id: "omarchy-git:install", title: "Install from Git URL", subtitle: "Type or paste an https:// URL, then press ↩",
                 parent: Self.git, icon: .symbol("arrow.down.circle"), action: .builtin("omarchy.install-git"), keepOpen: true,
                 source: "omarchy", searchable: false),
            Item(id: "omarchy:install-clipboard", title: "Install from Copied URL", subtitle: "Copy a theme repository's https:// URL, then press ↩",
                 parent: root, icon: .symbol("doc.on.clipboard"), keywords: ["omarchy", "install", "github", "url", "clipboard", "paste"],
                 action: .builtin("omarchy.install-clipboard"), keepOpen: true, order: 6, source: "omarchy"),
            Item(id: "omarchy:import", title: "Import Local Theme…", subtitle: "A folder with a colors.toml", parent: root,
                 icon: .symbol("folder.badge.plus"), keywords: ["omarchy", "import", "folder"], action: .builtin("omarchy.import-local"),
                 order: 7, source: "omarchy"),
            Item(id: "omarchy:refresh", title: catalogs ? "Refresh Theme List" : "Download Theme List",
                 subtitle: catalogs ? "Check Omarchy and omarchytheme.com for new themes" : "Fetch the lists of official and community themes",
                 parent: root, icon: .symbol("arrow.clockwise"), keywords: ["omarchy", "refresh", "themes"],
                 action: .builtin("omarchy.refresh"), keepOpen: true, order: catalogs ? 9 : 0, source: "omarchy"),
        ]
        let official = officialToImport(), community = communityToImport()
        if !official.isEmpty {
            items.append(Item(id: "omarchy:import-all-official", title: "Import All Official Themes",
                              subtitle: "\(official.count) theme\(official.count == 1 ? "" : "s") from Omarchy itself, with their wallpapers",
                              parent: root, icon: .symbol("square.and.arrow.down.on.square"), keywords: ["omarchy", "import", "all", "official"],
                              action: .builtin("omarchy.import-all-official"), confirm: true, keepOpen: true, order: 1, source: "omarchy"))
        }
        if !community.isEmpty {
            items.append(Item(id: "omarchy:import-all-community", title: "Import All Community Themes",
                              subtitle: "\(community.count) theme\(community.count == 1 ? "" : "s") from omarchytheme.com; this can take a few minutes",
                              parent: root, icon: .symbol("square.and.arrow.down.on.square"), keywords: ["omarchy", "import", "all", "community"],
                              action: .builtin("omarchy.import-all-community"), confirm: true, keepOpen: true, order: 2, source: "omarchy"))
        }
        if !records.isEmpty {
            items.append(Item(id: "omarchy:update-all", title: "Check for Updates", subtitle: "Fetch newer versions of installed Omarchy themes",
                              parent: root, icon: .symbol("arrow.triangle.2.circlepath"), keywords: ["omarchy", "update"],
                              action: .builtin("omarchy.update-all"), keepOpen: true, order: 8, source: "omarchy"))
        }
        if let status = statusRow() { items.append(status) }

        // Installed themes: in Appearance › Themes, in name order with Kadomo's own.
        let names = officialNames
        for rec in records {
            var subtitle = "Omarchy · " + rec.source.summary
            if rec.compatibilityStatus == .stale { subtitle += " · using its last good colors" }
            if let error = rec.lastError { subtitle += " · \(error)" }
            items.append(Item(
                id: "omarchy-theme:\(rec.id)", title: title(rec, names), subtitle: subtitle, parent: Categories.themes,
                icon: .symbol("swatchpalette"), keywords: ["omarchy", "theme", rec.slug, rec.author ?? ""].filter { !$0.isEmpty },
                action: .builtin("omarchy.apply:\(rec.id)"),
                secondary: [
                    SecondaryAction("Apply", .builtin("omarchy.apply:\(rec.id)"), icon: .symbol("checkmark")),
                    SecondaryAction("Update", .builtin("omarchy.update:\(rec.id)"), icon: .symbol("arrow.triangle.2.circlepath")),
                    SecondaryAction("Show in Finder", .revealInFinder(service.library.themeDirectory(rec.slug)), icon: .symbol("folder")),
                    SecondaryAction("Uninstall", .builtin("omarchy.remove:\(rec.id)"), icon: .symbol("trash"), confirm: true),
                ],
                hint: rec.id == activeThemeID ? "current" : nil, keepOpen: true, source: "omarchy"))
        }

        // Appearance › Uninstall Custom Themes: only while something is installed. Kadomo's own themes never appear here.
        if !records.isEmpty {
            let n = records.count
            items.append(Item(id: Self.uninstall, title: "Uninstall Custom Themes", subtitle: "\(n) imported Omarchy theme\(n == 1 ? "" : "s")",
                              kind: .category, parent: Categories.appearance, icon: .symbol("trash"),
                              keywords: ["uninstall", "remove", "delete", "omarchy", "themes"], hint: working, order: 21, source: "omarchy"))
            items.append(Item(id: "omarchy:remove-all", title: "Uninstall All Custom Themes",
                              subtitle: "Remove all \(n) imported theme\(n == 1 ? "" : "s") and their wallpapers",
                              parent: Self.uninstall, icon: .symbol("trash"), keywords: ["omarchy", "uninstall", "remove", "delete", "all"],
                              action: .builtin("omarchy.remove-all"), confirm: true, keepOpen: true, order: -1, source: "omarchy"))
            for rec in records {
                items.append(Item(id: "omarchy-uninstall:\(rec.id)", title: title(rec, names), subtitle: "Remove this theme and its wallpapers",
                                  parent: Self.uninstall, icon: .symbol("swatchpalette"),
                                  keywords: ["uninstall", "remove", "delete", rec.slug], action: .builtin("omarchy.remove:\(rec.id)"),
                                  hint: rec.id == activeThemeID ? "current" : nil, confirm: true, keepOpen: true, source: "omarchy"))
            }
        }

        let installedIDs = Set(records.map(\.id))
        let included = includedOfficial
        for entry in officialEntries() {
            let id = "official:\(entry.slug)"
            let have = installedIDs.contains(id)
            let retired = entry.release.map { "From Omarchy \($0), no longer in Omarchy · " } ?? ""
            let item: Item
            if have {
                item = Item(id: "omarchy-official:\(entry.slug)", title: entry.title, subtitle: retired + "Installed · ↩ updates it",
                            parent: Self.official, icon: .symbol("checkmark.circle"), keywords: ["omarchy", "official", entry.slug],
                            action: .builtin("omarchy.update:\(id)"),
                            secondary: [SecondaryAction("Apply", .builtin("omarchy.apply:\(id)"), icon: .symbol("checkmark"))],
                            hint: id == activeThemeID ? "current" : "installed", keepOpen: true, order: entry.release == nil ? 0 : 1, source: "omarchy")
            } else if included.contains(entry.slug) {
                item = Item(id: "omarchy-official:\(entry.slug)", title: entry.title, subtitle: "Included with Kadomo · ↩ applies it from Themes",
                            parent: Self.official, icon: .symbol("checkmark.seal"), keywords: ["omarchy", "official", entry.slug],
                            action: .builtin("theme.kadomo:\(entry.slug)"), hint: "included", keepOpen: true,
                            order: entry.release == nil ? 0 : 1, source: "omarchy")
            } else {
                item = Item(id: "omarchy-official:\(entry.slug)", title: entry.title, subtitle: retired + "↩ installs and applies it",
                            parent: Self.official, icon: .symbol("arrow.down.circle"), keywords: ["omarchy", "official", entry.slug],
                            action: .builtin("omarchy.install-official:\(entry.slug)"), keepOpen: true,
                            order: entry.release == nil ? 0 : 1, source: "omarchy")
            }
            items.append(item)
        }
        if cache.official == nil {
            items.append(Item(id: "omarchy:refresh-official", title: "Load Official Themes", subtitle: "Lists the themes in Omarchy's repository",
                              parent: Self.official, icon: .symbol("arrow.clockwise"), action: .builtin("omarchy.refresh-official"),
                              keepOpen: true, order: -1, source: "omarchy", searchable: false))
        }

        for entry in cache.community?.themes ?? [] {
            let id = installID(entry)
            let have = id.map(installedIDs.contains) ?? false
            var about = [entry.author.map { "by \($0)" }, entry.description].compactMap { $0 }.joined(separator: " · ")
            if entry.builtin { about = "Official · " + about }
            var secondary = [SecondaryAction("Open Repository", .openURL(entry.repository), icon: .symbol("safari"))]
            if let id, have { secondary.insert(SecondaryAction("Apply", .builtin("omarchy.apply:\(id)"), icon: .symbol("checkmark")), at: 0) }
            items.append(Item(
                id: "omarchy-community:\(entry.slug)", title: entry.name,
                subtitle: have ? "Installed · ↩ updates it" + (about.isEmpty ? "" : " · " + about) : about, parent: Self.community,
                icon: .symbol(have ? "checkmark.circle" : "arrow.down.circle"),
                keywords: ["omarchy", "community", entry.author ?? "", entry.slug].filter { !$0.isEmpty },
                action: .builtin(have ? "omarchy.update:\(id ?? "")" : "omarchy.install-community:\(entry.slug)"),
                secondary: secondary, hint: id != nil && id == activeThemeID ? "current" : (have ? "installed" : nil),
                keepOpen: true, source: "omarchy"))
        }
        if cache.community == nil {
            items.append(Item(id: "omarchy:refresh-community", title: "Load Community Themes", subtitle: "omarchytheme.com, a third-party catalog",
                              parent: Self.community, icon: .symbol("arrow.clockwise"), action: .builtin("omarchy.refresh-community"),
                              keepOpen: true, order: -1, source: "omarchy", searchable: false))
        }
        return items
    }

    private func statusRow() -> Item? {
        let text: String, icon: String
        if let running {
            text = running.message + (queued.isEmpty ? "" : " · then \(queued.count) more")
            icon = "hourglass"
        } else if let problem = catalogErrors.values.sorted().first ?? problems.first {
            text = problem
            icon = "exclamationmark.triangle"
        } else {
            return nil
        }
        return Item(id: "omarchy:status", title: text, kind: .info, parent: Self.root, icon: .symbol(icon), order: -10,
                    source: "omarchy", searchable: false)
    }

    // MARK: Commands

    func perform(_ verb: String, _ arg: String, input: String?) -> Bool {
        switch verb {
        case "omarchy.apply":
            if let error = activate?(arg) { notify?(error, true) }
        case "omarchy.install-official":
            let (revision, fallback) = officialSource(arg)
            install("official:\(arg)", "Installing \(OmarchyNames.display(arg))…") { s in
                try await s.installOfficial(arg, revision: revision, fallback: fallback)
            }
        case "omarchy.install-community":
            guard let entry = cache.community?.themes.first(where: { $0.slug == arg }) else {
                notify?("No community theme '\(arg)'; refresh the list", true)
                break
            }
            install(installID(entry) ?? arg, "Installing \(entry.name)…") { s in try await s.installCommunity(entry) }
        case "omarchy.import-all-official":
            let entries = officialToImport().map { e in
                let (revision, fallback) = officialSource(e.slug)
                let slug = e.slug
                return (name: e.title, work: { @Sendable (s: OmarchyThemeService) async throws -> OmarchyThemeRecord in
                    try await s.installOfficial(slug, revision: revision, fallback: fallback)
                })
            }
            installMany("import-all:official", "every official Omarchy theme", entries)
        case "omarchy.import-all-community":
            let entries = communityToImport().map { entry in
                (name: entry.name, work: { @Sendable (s: OmarchyThemeService) async throws -> OmarchyThemeRecord in
                    try await s.installCommunity(entry)
                })
            }
            installMany("import-all:community", "every community Omarchy theme", entries)
        case "omarchy.install-git":
            guard let url = input, !url.isEmpty else {
                notify?("Type or paste an https:// Git URL, then press ↩", true)
                break
            }
            installGit(url)
        case "omarchy.install-clipboard":
            let text = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard text.lowercased().hasPrefix("https://") else {
                notify?("Copy a theme repository's https:// URL first, or use Install from Git", true)
                break
            }
            installGit(text)
        case "omarchy.import-local":
            chooseFolder()
            return false
        case "omarchy.update":
            update([arg])
        case "omarchy.update-all":
            update(records.map(\.id))
        case "omarchy.remove":
            let name = record(arg).map { title($0, officialNames) } ?? arg
            run("remove:\(arg)", "Uninstalling \(name)…", apply: false) { s, _ in
                try s.removeTheme(id: arg)
                return ("Uninstalled \(name)", nil)
            }
        case "omarchy.remove-all":
            let ids = records.map(\.id)
            guard !ids.isEmpty else { notify?("No Omarchy themes installed", false); break }
            run("remove-all", "Uninstalling \(ids.count) Omarchy themes…", apply: false) { s, _ in
                let failed = s.removeThemes(ids: ids)
                if !failed.isEmpty { throw OmarchyInstallError("could not uninstall " + failed.joined(separator: "; ")) }
                return ("Uninstalled \(ids.count) Omarchy theme\(ids.count == 1 ? "" : "s")", nil)
            }
        case "omarchy.refresh":
            refreshCatalog(official: true)
            refreshCatalog(official: false)
        case "omarchy.refresh-official":
            refreshCatalog(official: true)
        case "omarchy.refresh-community":
            refreshCatalog(official: false)
        default:
            notify?("Unknown Omarchy command '\(verb)'", true)
        }
        return true
    }

    /// The commit to install an official theme from, and the release for one Omarchy dropped.
    private func officialSource(_ slug: String) -> (revision: String?, fallback: String?) {
        (cache.official?.themes.contains(slug) == true ? cache.official?.revision : nil, retiredRelease(slug))
    }

    private func installGit(_ url: String) {
        do {
            let loc = try OmarchyGitLocation.parse(url)
            install("git:\(loc.repository)", "Installing \(loc.themeName)…") { s in try s.installFromGit(url) }
        } catch {
            notify?(error.message, true)
        }
    }

    private func install(_ key: String, _ message: String, _ work: @escaping @Sendable (OmarchyThemeService) async throws -> OmarchyThemeRecord) {
        run(key, message, apply: true) { s, _ in
            let rec = try await work(s)
            let warning = rec.warnings.isEmpty ? "" : " (\(rec.warnings.count) note\(rec.warnings.count == 1 ? "" : "s"): kadomo-menu omarchy list)"
            return ("Installed Omarchy \(rec.name)\(warning)", rec.id)
        }
    }

    /// Installs several themes in one job, saying "3 of 18 · Nord" as it goes.
    /// Nothing is applied. One that fails does not stop the rest; the result
    /// lists how many failed and why (the first three).
    private func installMany(_ key: String, _ label: String,
                             _ entries: [(name: String, work: @Sendable (OmarchyThemeService) async throws -> OmarchyThemeRecord)]) {
        guard !entries.isEmpty else { notify?("Nothing new to import", false); return }
        let total = entries.count
        run(key, "Installing \(label)…", apply: false) { s, progress in
            var installed = 0
            var failed: [(String, String)] = []
            for (i, entry) in entries.enumerated() {
                progress("Installing \(i + 1) of \(total) · \(entry.name)")
                do {
                    _ = try await entry.work(s)
                    installed += 1
                } catch {
                    failed.append((entry.name, (error as? OmarchyInstallError)?.message ?? error.localizedDescription))
                }
            }
            let done = "Installed \(installed) theme\(installed == 1 ? "" : "s")"
            if failed.isEmpty { return (done + " · find them in Appearance › Themes", nil) }
            let reasons = failed.prefix(3).map { "\($0.0) (\($0.1))" }.joined(separator: ", ") + (failed.count > 3 ? ", …" : "")
            throw OmarchyInstallError(installed == 0 ? "Couldn't install \(label): \(reasons)" : "\(done). \(failed.count) failed: \(reasons)")
        }
    }

    private func update(_ ids: [String], message: String? = nil) {
        guard !ids.isEmpty else { return }
        run("update", message ?? (ids.count == 1 ? "Checking \(record(ids[0])?.name ?? ids[0]) for updates…" : "Checking \(ids.count) themes for updates…"), apply: true) { s, progress in
            var updated: [String] = [], failed: [String] = []
            let active = ActiveThemeState.load().activeTheme
            var reapply: String?
            for (i, id) in ids.enumerated() {
                if ids.count > 1 { progress("Checking \(i + 1) of \(ids.count) · \(s.library.record(id: id)?.name ?? id)") }
                do {
                    if case .updated(let rec) = try await s.updateTheme(id: id) {
                        updated.append(rec.name)
                        // The theme on screen changed: show the new version everywhere.
                        if active.provider == .omarchy, active.themeId == id { reapply = id }
                    }
                } catch {
                    failed.append("\(s.library.record(id: id)?.name ?? id): \(error)")
                }
            }
            if !failed.isEmpty { throw OmarchyInstallError("update failed for " + failed.joined(separator: "; ")) }
            return (updated.isEmpty ? "Omarchy themes are up to date" : "Updated " + updated.joined(separator: ", "), reapply)
        }
    }

    private func refreshCatalog(official: Bool) {
        let key = official ? "official" : "community"
        run("catalog:\(key)", official ? "Loading official themes…" : "Loading community themes…", apply: false) { s, _ in
            if official {
                let listing = try await s.discoverOfficialThemes()
                return ("\(listing.themes.count) official themes", nil)
            }
            let listing = try await s.discoverCommunityThemes()
            return ("\(listing.themes.count) community themes", nil)
        }
    }

    /// One piece of background work. `work` gets the service and a way to say
    /// how far it has got; it returns what to tell the user and, for
    /// installs, the theme to apply.
    private struct Job {
        let key: String
        let message: String
        let apply: Bool
        let generation: Int
        let work: @Sendable (OmarchyThemeService, @escaping @Sendable (String) -> Void) async throws -> (String, String?)
    }

    private func isQueued(_ key: String) -> Bool {
        running?.key == key || queued.contains { $0.key == key }
    }

    /// Queues a job. Jobs run one at a time, off the main thread; after each
    /// the library and the cache are reloaded and, for installs, the theme is
    /// applied unless the user picked another theme after asking for it.
    private func run(_ key: String, _ message: String, apply: Bool,
                     _ work: @escaping @Sendable (OmarchyThemeService, @escaping @Sendable (String) -> Void) async throws -> (String, String?)) {
        guard !isQueued(key) else { notify?("Already working on it: \(message)", false); return }
        queued.append(Job(key: key, message: message, apply: apply, generation: themeGeneration?() ?? 0, work: work))
        if running == nil { startNext() } else { onChange?() }
    }

    private func startNext() {
        guard running == nil, !queued.isEmpty else { return }
        let job = queued.removeFirst()
        running = (job.key, job.message)
        onChange?()
        let service = self.service
        let key = job.key
        let progress: @Sendable (String) -> Void = { [weak self] text in
            Task { @MainActor in
                guard let self, self.running?.key == key else { return }
                self.running?.message = text
                self.onChange?()
            }
        }
        Task.detached(priority: .userInitiated) {
            let outcome: Result<(String, String?), Error>
            do { outcome = .success(try await job.work(service, progress)) } catch { outcome = .failure(error) }
            let (records, problems) = service.library.records()
            let cache = service.loadCache()
            let failure: String? = if case .failure(let e) = outcome { (e as? OmarchyInstallError)?.message ?? e.localizedDescription } else { nil }
            let success: (String, String?)? = try? outcome.get()
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.running = nil
                self.cache = cache
                if key.hasPrefix("catalog:") { self.catalogErrors[key] = failure.map { "Could not refresh: \($0)" } }
                self.setRecords(records, problems)
                if let failure {
                    self.notify?(failure, true)
                } else if let (text, themeID) = success {
                    if job.apply, let themeID, (self.themeGeneration?() ?? 0) == job.generation, let error = self.activate?(themeID) {
                        self.notify?(error, true)
                    } else {
                        self.notify?(text, false)
                    }
                }
                self.startNext()
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Import an Omarchy Theme"
        panel.message = "Choose a theme folder with a colors.toml. Kadomo copies its colors and preview; nothing in it runs."
        panel.prompt = "Import"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK, let path = panel.url?.path else { return }
            MainActor.assumeIsolated {
                self?.install("local:\(path)", "Importing \((path as NSString).lastPathComponent)…") { s in try s.importLocalTheme(path) }
            }
        }
    }

    // MARK: Status and CLI

    func statusLines(activeThemeID: String?) -> [String] {
        var lines = ["Omarchy themes: \(records.count) installed in \((service.library.root as NSString).abbreviatingWithTildeInPath) · adapter \(OmarchyAdapter.version)"]
        if let o = cache.official { lines.append("  official list: \(o.themes.count) themes at \(o.branch)@\(o.revision.prefix(7)), fetched \(o.fetchedAt.formatted())") }
        if let c = cache.community { lines.append("  community list: \(c.themes.count) themes, fetched \(c.fetchedAt.formatted())") }
        for rec in records where rec.compatibilityStatus != .compatible || rec.lastError != nil {
            lines.append("  \(rec.id): \(rec.compatibilityStatus.rawValue)\(rec.lastError.map { " · \($0)" } ?? "")")
        }
        lines += (problems + catalogErrors.values.sorted()).map { "  \($0)" }
        if let running { lines.append("  running: \(running.message)") }
        lines += queued.map { "  queued: \($0.message)" }
        return lines
    }

    static let cliHelp = """
    usage: kadomo-menu omarchy <command>
      status                         installed count, catalogs, problems
      list                           installed Omarchy themes (* active)
      official [--refresh]           themes in Omarchy's repository
      community [<text>] [--refresh] themes in the omarchytheme.com catalog
      install <name|slug|https-url>  install, then apply (--no-apply to only install)
      import <folder>                copy a local theme folder in, then apply
      check <folder>                 would this folder install? nothing is copied
      apply <id>                     make an installed theme the active one
      update [<id>]                  fetch newer versions (all when no id)
      remove <id> | --all            delete an installed theme, or all of them
    """

    func handleCLI(_ args: [String]) async -> IPCResponse {
        let sub = args.first ?? "status"
        let rest = Array(args.dropFirst())
        let service = self.service
        func reload() async {
            let (records, problems) = await Task.detached { service.library.records() }.value
            cache = service.loadCache()
            loaded = true
            setRecords(records, problems)
        }
        func offMain<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async -> Result<T, OmarchyInstallError> {
            await Task.detached(priority: .userInitiated) { () -> Result<T, OmarchyInstallError> in
                do { return .success(try await work()) } catch {
                    return .failure((error as? OmarchyInstallError) ?? OmarchyInstallError(error.localizedDescription))
                }
            }.value
        }
        func installThenApply(_ work: @escaping @Sendable () async throws -> OmarchyThemeRecord) async -> IPCResponse {
            switch await offMain(work) {
            case .failure(let error):
                await reload()
                return .fail(error.message)
            case .success(let rec):
                await reload()
                var out = "installed \(rec.name) (\(rec.id))"
                if !rec.warnings.isEmpty { out += "\n" + rec.warnings.map { "  note: \($0)" }.joined(separator: "\n") }
                if !rest.contains("--no-apply") {
                    if let error = activate?(rec.id) { return .fail(out + "\n" + error) }
                    out += "\napplied"
                }
                return .ok(out)
            }
        }

        switch sub {
        case "status":
            if !loaded { await reload() }
            return .ok(statusLines(activeThemeID: nil).joined(separator: "\n"))
        case "list":
            await reload()
            let active = await MainActor.run { ActiveThemeState.load().activeTheme }
            if records.isEmpty { return .ok("no Omarchy themes installed (kadomo-menu omarchy official, then install <name>)") }
            return .ok(records.map { rec in
                let mark = active.provider == .omarchy && active.themeId == rec.id ? "*" : " "
                var line = "\(mark) \(rec.id.padding(toLength: 44, withPad: " ", startingAt: 0)) \(rec.name.padding(toLength: 22, withPad: " ", startingAt: 0)) \(rec.compatibilityStatus.rawValue)"
                if let rev = rec.sourceRevision { line += " @\(rev.prefix(7))" }
                if let e = rec.lastError { line += "  (\(e))" }
                return line + rec.warnings.map { "\n    note: \($0)" }.joined()
            }.joined(separator: "\n"))
        case "official":
            if rest.contains("--refresh") || cache.official == nil {
                if case .failure(let m) = await offMain({ try await service.discoverOfficialThemes() }) {
                    if cache.official == nil { return .fail("could not list official themes: \(m.message)") }
                }
                await reload()
            }
            guard let official = cache.official else { return .fail("no official list") }
            let have = Set(records.map(\.id))
            let retired = (cache.community?.themes ?? []).filter { $0.builtin && !official.themes.contains($0.slug) }
                .compactMap { e in service.officialRelease(of: e).map { (e.slug, $0) } }
            return .ok((official.themes.map { "\(have.contains("official:\($0)") ? "i" : " ") \($0)" }
                        + retired.map { "\(have.contains("official:\($0.0)") ? "i" : " ") \($0.0)  (Omarchy \($0.1); no longer in Omarchy)" })
                .joined(separator: "\n"))
        case "community":
            if rest.contains("--refresh") || cache.community == nil {
                if case .failure(let m) = await offMain({ try await service.discoverCommunityThemes() }) {
                    if cache.community == nil { return .fail("the community catalog is unavailable: \(m.message)") }
                }
                await reload()
            }
            let query = rest.first { !$0.hasPrefix("--") }?.lowercased()
            let themes = (cache.community?.themes ?? []).filter { t in
                guard let query else { return true }
                return [t.slug, t.name, t.author ?? "", t.description ?? ""].contains { $0.lowercased().contains(query) }
            }
            return .ok(themes.map { "\($0.slug.padding(toLength: 28, withPad: " ", startingAt: 0)) \($0.name)\($0.author.map { " · by \($0)" } ?? "")\($0.builtin ? " · official" : "")" }
                .joined(separator: "\n"))
        case "install":
            guard let what = rest.first(where: { !$0.hasPrefix("--") }) else { return .fail("usage: kadomo-menu omarchy install <name|slug|https-url>", status: 2) }
            if what.lowercased().hasPrefix("https://") {
                return await installThenApply { try service.installFromGit(what) }
            }
            if let entry = cache.community?.themes.first(where: { $0.slug == what }), !entry.builtin {
                return await installThenApply { try await service.installCommunity(entry) }
            }
            let revision = cache.official?.themes.contains(what) == true ? cache.official?.revision : nil
            let fallback = retiredRelease(what)
            return await installThenApply { try await service.installOfficial(what, revision: revision, fallback: fallback) }
        case "import":
            guard let path = rest.first(where: { !$0.hasPrefix("--") }) else { return .fail("usage: kadomo-menu omarchy import <folder>", status: 2) }
            return await installThenApply { try service.importLocalTheme(path) }
        case "check":
            guard let path = rest.first else { return .fail("usage: kadomo-menu omarchy check <folder>", status: 2) }
            switch service.checkCompatibility(path) {
            case .failure(let e): return .fail("incompatible: \(e.message)")
            case .success(let (appearance, warnings)):
                return .ok((["compatible: \(appearance.appearance), background \(appearance.background.hexString), accent \(appearance.accent.hexString)"]
                            + warnings.map { "  note: \($0)" }).joined(separator: "\n"))
            }
        case "apply":
            guard let id = rest.first else { return .fail("usage: kadomo-menu omarchy apply <id>", status: 2) }
            if !loaded { await reload() }
            if let error = activate?(id) { return .fail(error) }
            return .ok("applied \(record(id)?.name ?? id)")
        case "update":
            let ids = rest.first.map { [$0] } ?? records.map(\.id)
            var lines: [String] = [], failed = false
            for id in ids {
                switch await offMain({ try await service.updateTheme(id: id) }) {
                case .success(.updated(let rec)): lines.append("updated \(rec.name) @\(rec.sourceRevision?.prefix(7) ?? "?")")
                case .success(.upToDate): lines.append("\(id): up to date")
                case .success(.notApplicable): lines.append("\(id): imported from a folder; import it again to update")
                case .failure(let m): lines.append("\(id): \(m.message) (the installed version stays)"); failed = true
                }
            }
            await reload()
            if let active = activeIDIfOmarchy(), ids.contains(active) { _ = activate?(active) }
            return IPCResponse(status: failed ? 1 : 0, output: lines.isEmpty ? "nothing installed" : lines.joined(separator: "\n"))
        case "remove":
            guard let id = rest.first else { return .fail("usage: kadomo-menu omarchy remove <id> | --all", status: 2) }
            if id == "--all" {
                await reload()
                let ids = records.map(\.id)
                if ids.isEmpty { return .ok("no Omarchy themes installed") }
                let failed = await Task.detached(priority: .userInitiated) { service.removeThemes(ids: ids) }.value
                await reload()
                if !failed.isEmpty { return .fail("could not remove " + failed.joined(separator: "; ")) }
                return .ok("removed \(ids.count) Omarchy theme\(ids.count == 1 ? "" : "s")")
            }
            let result = await offMain { try service.removeTheme(id: id) }
            await reload()
            if case .failure(let m) = result { return .fail(m.message) }
            return .ok("removed \(id)")
        case "help", "-h", "--help":
            return .ok(Self.cliHelp)
        default:
            return .fail(Self.cliHelp, status: 2)
        }
    }

    private func activeIDIfOmarchy() -> String? {
        let active = ActiveThemeState.load().activeTheme
        return active.provider == .omarchy ? active.themeId : nil
    }
}
#endif
