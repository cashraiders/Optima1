import Foundation
import Observation

@MainActor
@Observable
final class ApogeeCatalog {
    private(set) var objects: [ZenithObject] = []
    private(set) var status: ApogeeCatalogStatus = .snapshot
    private(set) var updatedAt: Date?
    private(set) var lastCheckAt: Date?
    private(set) var lastError: String?
    private(set) var isRefreshing = false
    private(set) var quality: ApogeeCatalogQuality = .archive
    private(set) var feedReports: [ApogeeFeedReport] = []
    private(set) var addedObjects: [ZenithObject] = []
    let source = "CelesTrak"

    var privacyURL: URL? { transport.privacyURL }

    @ObservationIgnored private let transport: ApogeeCatalogTransport
    @ObservationIgnored private let storage: ApogeeCatalogStorage
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var document: ApogeeCatalogDocument?
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var periodicTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refreshGeneration = UUID()
    @ObservationIgnored private var activeSocket: URLSessionWebSocketTask?
    @ObservationIgnored private var activeGeneration = UUID()
    @ObservationIgnored private var verifiedSocket = false
    @ObservationIgnored private var latestMessage = Date.distantPast
    @ObservationIgnored private var fallbackStatus: ApogeeCatalogStatus = .snapshot
    @ObservationIgnored private var hostRevision: String?
    @ObservationIgnored private var lookups: [Int: Task<ZenithObject, Error>] = [:]
    @ObservationIgnored private var searchAttempts: [Int: Date] = [:]
    @ObservationIgnored private var temporaryObjects: [Int: ZenithObject] = [:]

    private let minimumPublicInterval: TimeInterval = 7_200
    private let publicAttemptsKey = "ApogeeCatalogCelesTrakGroupAttempts"
    private let legacyPublicAttemptKey = "ApogeeCatalogCelesTrakLastAttempt"

    init(transport: ApogeeCatalogTransport? = nil, storage: ApogeeCatalogStorage? = nil, defaults: UserDefaults = .standard) {
        self.transport = transport ?? .init()
        self.storage = storage ?? .init()
        self.defaults = defaults
        restoreLocalDocuments()
    }

    func start() {
        guard streamTask == nil else { return }
        let generation = UUID()
        activeGeneration = generation
        streamTask = Task { [weak self] in
            await self?.runSocketLoop(generation: generation)
        }
        periodicTask = Task { [weak self] in
            await self?.runRefreshLoop()
        }
    }

    func stop() {
        activeGeneration = UUID()
        streamTask?.cancel()
        streamTask = nil
        periodicTask?.cancel()
        periodicTask = nil
        refreshTask?.cancel()
        refreshTask = nil
        refreshGeneration = UUID()
        isRefreshing = false
        closeActiveSocket()
        status = fallbackStatus.isOnline ? .cached : fallbackStatus
    }

    func refresh() async {
        if let refreshTask {
            await refreshTask.value
            return
        }
        let generation = UUID()
        refreshGeneration = generation
        isRefreshing = true
        let task = Task<Void, Never> { [weak self] in
            await self?.performRefresh()
        }
        refreshTask = task
        await task.value
        if refreshGeneration == generation {
            refreshTask = nil
            isRefreshing = false
        }
    }

    func object(id: String) -> ZenithObject? {
        objects.first { $0.id == id }
    }

    func objects(in category: ZenithCategory) -> [ZenithObject] {
        objects.filter { $0.category == category }
    }

    func count(in category: ZenithCategory) -> Int {
        objects.lazy.filter { $0.category == category }.count
    }

    func lookup(_ number: Int) async throws -> ZenithObject {
        guard ApogeeNoradIdentifier.isSupported(number) else { throw ApogeeLookupFailure.invalidNumber }
        if let existing = objects.first(where: { $0.catalogNumber == number }) { return existing }
        if let recent = temporaryObjects[number] { return recent }
        if let previous = lookups[number] { return try await previous.value }
        if let date = searchAttempts[number], Date.now.timeIntervalSince(date) < minimumPublicInterval {
            throw ApogeeLookupFailure.tryLater
        }
        let operation = Task { [transport] in
            try await transport.lookupPublicObject(number)
        }
        lookups[number] = operation
        defer { lookups[number] = nil }
        do {
            let object = try await operation.value
            temporaryObjects[number] = object
            return object
        } catch let error as ApogeeLookupFailure {
            if error == .missing { searchAttempts[number] = .now }
            throw error
        }
    }

    func remember(_ object: ZenithObject) throws {
        guard let number = object.catalogNumber, ApogeeNoradIdentifier.isSupported(number) else { throw ApogeeLookupFailure.invalidNumber }
        if objects.contains(where: { $0.id == object.id }) { return }
        let replacement = addedObjects + [object]
        try storage.saveAdded(replacement)
        addedObjects = replacement
        temporaryObjects[number] = nil
        rebuildObjects()
    }

    func hasObject(_ id: String) -> Bool {
        objects.contains { $0.id == id }
    }

    func refreshAge(at date: Date = .now) -> TimeInterval? {
        updatedAt.map { max(0, date.timeIntervalSince($0)) }
    }

    private func restoreLocalDocuments() {
        addedObjects = storage.loadAdded()
        if let bundled = storage.loadBundled() {
            apply(bundled, save: false)
        }
        if let saved = storage.loadSaved() {
            apply(saved, save: false)
            if saved.feeds.contains(where: { $0.kind == .fresh }) {
                fallbackStatus = .cached
                status = .cached
            }
        }
        rebuildObjects()
    }

    private func rebuildObjects() {
        let publicObjects = document?.objects ?? []
        let indexed = Set(publicObjects.map(\.id))
        objects = publicObjects + addedObjects.filter { !indexed.contains($0.id) }
    }

    @discardableResult
    private func apply(_ incoming: ApogeeCatalogDocument, save: Bool) -> Bool {
        guard incoming.isValid else { return false }
        let merged = document?.merging(incoming) ?? incoming
        let changed = document != merged
        if changed {
            document = merged
            rebuildObjects()
            updatedAt = merged.effectiveDate
            feedReports = merged.feeds.map(ApogeeFeedReport.init)
            if save { try? storage.save(merged) }
        }
        quality = merged.quality(at: .now)
        return changed
    }

    private func runRefreshLoop() async {
        while !Task.isCancelled {
            await refresh()
            do {
                try await Task.sleep(for: .seconds(minimumPublicInterval))
            } catch {
                return
            }
        }
    }

    private func performRefresh() async {
        lastError = nil
        lastCheckAt = .now
        if !verifiedSocket { status = .connecting }
        do {
            if let activeSocket, verifiedSocket {
                try? await transport.requestRefresh(from: activeSocket, revision: hostRevision)
            }
            let hosted = try await transport.hostedCatalog()
            try Task.checkCancellation()
            updateFromHost(hosted)
        } catch {
            guard !Task.isCancelled else { return }
            if !verifiedSocket {
                lastError = "The hosted catalog could not be reached."
                if fallbackStatus.isOnline { fallbackStatus = .cached }
            }
        }
        if await updateFromPublicCatalog() { return }
        guard !Task.isCancelled else { return }
        if !verifiedSocket { status = fallbackStatus }
        quality = document?.quality(at: .now) ?? .archive
    }

    private func updateFromHost(_ incoming: ApogeeCatalogDocument) {
        hostRevision = incoming.revision
        let changed = apply(incoming, save: true)
        if changed || fallbackStatus == .snapshot { fallbackStatus = .hosted }
        status = verifiedSocket ? .live : fallbackStatus
    }

    private func duePublicGroups(at date: Date, attempts: [String: Double]) -> [ApogeePublicFeed] {
        let freshKeys = Set(document?.feeds.filter { feed in
            guard feed.kind == .fresh, let retrieval = feed.retrievalDate else { return false }
            let age = date.timeIntervalSince(retrieval)
            return age >= -120 && age < minimumPublicInterval
        }.map(\.key) ?? [])
        let previousAttempt = defaults.double(forKey: legacyPublicAttemptKey)
        return ApogeePublicFeed.curated.filter { feed in
            guard !freshKeys.contains(feed.key) else { return false }
            let lastAttempt = attempts[feed.key] ?? previousAttempt
            let age = date.timeIntervalSince1970 - lastAttempt
            return lastAttempt <= 0 || age >= minimumPublicInterval || age < -minimumPublicInterval
        }
    }

    private func updateFromPublicCatalog() async -> Bool {
        let date = Date.now
        var attempts = defaults.dictionary(forKey: publicAttemptsKey) as? [String: Double] ?? [:]
        let groups = duePublicGroups(at: date, attempts: attempts)
        guard !Task.isCancelled, !groups.isEmpty else { return false }
        for group in groups { attempts[group.key] = date.timeIntervalSince1970 }
        defaults.set(attempts, forKey: publicAttemptsKey)
        let feeds = await fetchPublicFeeds(groups, at: date)
        guard !Task.isCancelled, let catalog = ApogeeCatalogDocument.fromPublicFeeds(feeds) else { return false }
        let changed = apply(catalog, save: true)
        lastError = nil
        if changed { fallbackStatus = .publicCatalog }
        status = verifiedSocket ? .live : fallbackStatus
        return true
    }

    private func fetchPublicFeeds(_ definitions: [ApogeePublicFeed], at date: Date) async -> [ApogeeCatalogFeed] {
        return await withTaskGroup(of: ApogeeCatalogFeed?.self) { group in
            for definition in definitions {
                group.addTask { [transport] in
                    try? await transport.publicFeed(definition, at: date)
                }
            }
            var byKey: [String: ApogeeCatalogFeed] = [:]
            for await feed in group {
                if let feed { byKey[feed.key] = feed }
            }
            return definitions.compactMap { byKey[$0.key] }
        }
    }

    private func runSocketLoop(generation: UUID) async {
        var schedule = ApogeeReconnectSchedule()
        while owns(generation) {
            let verified = await connect(generation: generation)
            guard owns(generation) else { return }
            if verified { schedule.reset() }
            do {
                try await Task.sleep(for: schedule.next())
            } catch {
                return
            }
        }
    }

    private func owns(_ generation: UUID) -> Bool {
        !Task.isCancelled && activeGeneration == generation
    }

    private func connect(generation: UUID) async -> Bool {
        guard owns(generation), let socket = try? transport.socket(revision: hostRevision) else { return false }
        activeSocket = socket
        verifiedSocket = false
        latestMessage = .now
        socket.resume()
        let watchdog = Task { [weak self] in
            await self?.watchSocket(socket, generation: generation)
        }
        defer { watchdog.cancel() }
        do {
            while owns(generation) {
                let frame = try await transport.receive(from: socket)
                guard owns(generation) else { return false }
                latestMessage = .now
                try handle(frame)
            }
        } catch {
            guard owns(generation) else { return false }
        }
        guard owns(generation) else { return false }
        let wasVerified = verifiedSocket
        closeActiveSocket()
        if wasVerified {
            status = fallbackStatus.isOnline ? fallbackStatus : .cached
        }
        return wasVerified
    }

    private func watchSocket(_ socket: URLSessionWebSocketTask, generation: UUID) async {
        while owns(generation) {
            do {
                try await Task.sleep(for: .seconds(12))
            } catch {
                return
            }
            guard owns(generation), activeSocket === socket else { return }
            let limit: TimeInterval = verifiedSocket ? 65 : 24
            if Date.now.timeIntervalSince(latestMessage) > limit {
                socket.cancel(with: .goingAway, reason: nil)
                return
            }
        }
    }

    private func handle(_ frame: ApogeeCatalogMessage) throws {
        switch frame.type {
        case .ready:
            guard frame.protocolVersion == 1 else { throw ApogeeNetworkError.unsupportedProtocol }
            verifiedSocket = true
            status = .live
            lastError = nil
        case .catalog:
            guard verifiedSocket, let catalog = frame.catalog, catalog.isValid else { throw ApogeeNetworkError.unexpectedPayload }
            updateFromHost(catalog)
            lastError = nil
        case .heartbeat, .notModified:
            quality = document?.quality(at: .now) ?? .archive
        case .error:
            lastError = frame.message ?? "The catalog stream reported an error."
        }
    }

    private func closeActiveSocket() {
        activeSocket?.cancel(with: .goingAway, reason: nil)
        activeSocket = nil
        verifiedSocket = false
    }
}
