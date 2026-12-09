import AppKit

struct BundleMetaCache: Sendable {
    private struct Entry: Sendable {
        let modified: Date?
        let name: String
        let bundleID: String?
        let executable: String?
    }

    private let previous: [String: Entry]
    private var current: [String: Entry] = [:]

    init() { previous = [:] }

    init(reusing cache: BundleMetaCache) { previous = cache.current }

    mutating func metadata(for url: URL) -> (name: String, bundleID: String?, executable: String?) {
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate
        if let cached = previous[url.path], cached.modified == modified {
            current[url.path] = cached
            return (cached.name, cached.bundleID, cached.executable)
        }
        let bundle = Bundle(url: url)
        let bundleID = bundle?.bundleIdentifier
        let name =
            (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let executable = bundle?.object(forInfoDictionaryKey: "CFBundleExecutable") as? String
        let entry = Entry(modified: modified, name: name, bundleID: bundleID, executable: executable)
        current[url.path] = entry
        return (name, bundleID, executable)
    }
}

@MainActor
@Observable
final class AppIndex {
    private(set) var apps: [AppEntry] = []

    private struct MatchKey: Equatable {
        let query: String
        let limit: Int
        let entriesRevision: Int
        let rankingRevision: Int
    }

    private struct ResultsKey: Equatable {
        let query: String
        let entriesRevision: Int
        let rankingRevision: Int
        let visibilityRevision: Int
        let favoritesRevision: Int
    }

    /// Repeated renders for the same query reuse the ranking instead of re-matching every frame.
    @ObservationIgnored private var matchMemo = Memo<MatchKey, [AppEntry]>()
    @ObservationIgnored private var resultsMemo = Memo<ResultsKey, [AppEntry]>()
    @ObservationIgnored private var alphabeticalIndices: [Int] = []
    @ObservationIgnored private var normalizedSearchFields: [SearchFieldsNormalized] = []
    @ObservationIgnored private var discoveredSearchFields: [SearchFieldsNormalized] = []
    /// Bumped whenever `apps` changes, so both memos above name the entry set they were built from.
    private var entriesRevision = 0

    private static let systemActionEntries: [AppEntry] = SystemActionCatalog.all
        .map { command in
            AppEntry(
                id: command.entryID, name: command.name,
                url: URL(string: "tinycast://system-action/" + command.id.rawValue)!,
                bundleID: nil, kind: .systemAction)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

    private static let allWindowCommandEntries: [AppEntry] = WindowCommandCatalog.all
        .map { command in
            AppEntry(
                id: command.entryID, name: command.name,
                url: URL(string: "tinycast://window-command/" + command.id.rawValue)!,
                bundleID: nil, kind: .windowCommand)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

    private var discoveredEntries: [AppEntry] = []
    private var customCommandEntries: [AppEntry] = []
    private var dynamicToolEntries: [AppEntry] = []
    private var windowCommandEntries: [AppEntry] = []
    private var alternateNameCache = SpotlightNames.Cache()
    private var paneCache: SettingsPaneScanner.Cache?
    private var bundleMetaCache = BundleMetaCache()
    private var isRefreshing = false
    private var refreshPending = false
    private let ranking: LauncherRankingStore
    private var settings: AppSettings?

    init(ranking: LauncherRankingStore) {
        self.ranking = ranking
    }

    func setCustomCommands(_ commands: [CustomCommand]) {
        let entries = commands.map { command in
            AppEntry(
                id: command.entryID, name: command.name,
                url: URL(string: "tinycast://custom-command/" + command.id.uuidString)!,
                bundleID: nil, kind: .customCommand)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard entries != customCommandEntries else { return }
        customCommandEntries = entries
        publishEntries()
    }

    func setDynamicTools(_ tools: [DynamicTool]) {
        let entries = tools.map { tool in
            AppEntry(id: tool.id, name: tool.manifest.name, url: tool.directory, bundleID: nil, kind: .dynamicTool,
                dynamicToolKeyword: tool.manifest.keyword.lowercased())
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard entries != dynamicToolEntries else { return }
        dynamicToolEntries = entries
        publishEntries()
    }

    func setWindowCommandsVisible(_ visible: Bool) {
        let entries = visible ? Self.allWindowCommandEntries : []
        guard entries != windowCommandEntries else { return }
        windowCommandEntries = entries
        publishEntries()
    }

    func start(settings: AppSettings) {
        self.settings = settings
        observeSearchScopes()
    }

    /// Fires synchronously on main before the write lands, so the task re-arms, then rescans.
    private func observeSearchScopes() {
        withObservationTracking {
            _ = settings?.searchScopes
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeSearchScopes()
                await self.refresh()
            }
        }
    }

    func refresh() async {
        guard !isRefreshing else {
            refreshPending = true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        repeat {
            refreshPending = false
            let scopes = settings?.searchScopes ?? SearchScopes.defaults
            let reusing = alternateNameCache
            let reusingPanes = paneCache
            let reusingMeta = BundleMetaCache(reusing: bundleMetaCache)
            let result = await Task.detached(priority: .utility) {
                AppIndex.scan(
                    scopes: scopes, cache: SpotlightNames.Cache(reusing: reusing),
                    paneCache: reusingPanes, metaCache: reusingMeta)
            }.value
            alternateNameCache = result.cache
            paneCache = result.paneCache
            bundleMetaCache = result.metaCache
            guard result.entries != discoveredEntries else { continue }
            discoveredEntries = result.entries
            discoveredSearchFields = result.searchFields
            publishEntries()
        } while refreshPending
    }

    private struct ScanResult: Sendable {
        let entries: [AppEntry]
        let searchFields: [SearchFieldsNormalized]
        let cache: SpotlightNames.Cache
        let paneCache: SettingsPaneScanner.Cache?
        let metaCache: BundleMetaCache
    }

    nonisolated private static func scan(
        scopes: [String], cache: SpotlightNames.Cache, paneCache: SettingsPaneScanner.Cache?,
        metaCache: BundleMetaCache = BundleMetaCache()
    ) -> ScanResult {
        Signposts.interval("AppIndex.scan") {
            var cache = cache
            var metaCache = metaCache
            var seenBundleIDs = Set<String>()
            var result: [AppEntry] = []
            for url in SearchScopes.appBundles(in: scopes) {
                let (name, bundleID, executable) = metaCache.metadata(for: url)
                // Dedup by bundle id; the earliest scope wins.
                if let bundleID, !seenBundleIDs.insert(bundleID).inserted { continue }

                result.append(
                    AppEntry(
                        id: url.path, name: name, url: url, bundleID: bundleID,
                        kind: .application,
                        alternateNames: cache.alternateNames(for: url, displayName: name),
                        executableName: executable.flatMap {
                            $0.caseInsensitiveCompare(name) == .orderedSame ? nil : $0
                        }))
            }
            let apps = result.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            // Settings panes are `.appex` bundles, which carry no Spotlight alternate names.
            let (panes, panesCache) = SettingsPaneScanner.scan(cache: paneCache)
            let entries = apps + panes
            let searchFields = entries.map { SearchFieldsNormalized(from: $0.searchFields) }
            return ScanResult(
                entries: entries, searchFields: searchFields, cache: cache,
                paneCache: panesCache, metaCache: metaCache)
        }
    }

    private func publishEntries() {
        let commands = Self.systemActionEntries + windowCommandEntries + customCommandEntries
            + dynamicToolEntries + CommandCatalog.all
        let updated = discoveredEntries + commands
        guard updated != apps else { return }
        normalizedSearchFields = discoveredSearchFields + commands.map { SearchFieldsNormalized(from: $0.searchFields) }
        apps = updated
        alphabeticalIndices = updated.indices.sorted {
            updated[$0].name.localizedCaseInsensitiveCompare(updated[$1].name) == .orderedAscending
        }
        entriesRevision &+= 1
    }

    /// Ranked matches. Empty query returns the full alphabetical list.
    func matches(_ query: String, limit: Int = 200) -> [AppEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return apps }
        let key = MatchKey(
            query: q, limit: limit, entriesRevision: entriesRevision, rankingRevision: ranking.revision)
        let cached = matchMemo.value(for: key) { rank(q, limit: limit) }
        return cached
    }

    /// The launcher's ordered list: ranked matches minus hidden entries, favorites pinned first.
    func orderedResults(
        query: String, visibility: VisibilityStore, favorites: FavoritesStore
    ) -> [AppEntry] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let key = ResultsKey(
            query: q, entriesRevision: entriesRevision, rankingRevision: ranking.revision,
            visibilityRevision: visibility.revision, favoritesRevision: favorites.revision)
        let result = resultsMemo.value(for: key) {
            if !dynamicToolEntries.isEmpty, let invocation = DynamicToolInvocation(query: q),
                let tool = dynamicToolEntries.first(where: { $0.dynamicToolKeyword == invocation.keyword }),
                visibility.isVisible(tool)
            {
                return [tool]
            }
            // Filtering stays downstream of `matches` so that memo is never keyed on hidden state.
            let base = matches(q).filter(visibility.isVisible)
            guard q.isEmpty, !favorites.keys.isEmpty else { return base }
            let split = favorites.ordered(base)
            return split.favorites + split.rest
        }
        return result
    }

    private func rank(_ q: String, limit: Int) -> [AppEntry] {
        let learned = ranking.boosts(query: q)
        let query = FuzzyMatch.Query(q)
        var scored: [(index: Int, score: Int)] = []
        scored.reserveCapacity(apps.count)
        for index in alphabeticalIndices {
            guard let score = scoreOne(
                app: apps[index], fields: normalizedSearchFields[index], query: query, learned: learned)
            else { continue }
            scored.append((index, score))
        }
        // Stable sorting preserves the precomputed localized order for equal scores.
        scored.sort { $0.score > $1.score }
        return scored.prefix(max(0, limit)).map { apps[$0.index] }
    }

    private func scoreOne(
        app: AppEntry, fields: SearchFieldsNormalized, query: FuzzyMatch.Query, learned: [String: Int]
    ) -> Int? {
        guard query.characterSet.isSubset(of: fields.characterSet),
            let score = SearchRelevance.score(query: query, normalizedFields: fields)
        else { return nil }
        return score + (learned[app.preferenceKey] ?? 0)
    }
}
