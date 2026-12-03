import Foundation

enum ApogeeNetworkError: LocalizedError {
    case invalidURL
    case unexpectedPayload
    case unsupportedProtocol
    case requestRejected(Int)
    case excessivePayload

    var errorDescription: String? {
        switch self {
        case .invalidURL: "The catalog address is unavailable."
        case .unexpectedPayload: "The catalog returned an unreadable response."
        case .unsupportedProtocol: "The catalog stream uses an unsupported protocol."
        case let .requestRejected(status): "The catalog service returned HTTP \(status)."
        case .excessivePayload: "The catalog response exceeds the expected size."
        }
    }
}

struct ApogeeCatalogAddress {
    private let root: URL?

    init(bundle: Bundle = .main) {
        #if DEBUG
        let developmentURL = ProcessInfo.processInfo.environment["ORBITAL_LAB_CATALOG_URL"]
        #else
        let developmentURL: String? = nil
        #endif
        let buildURL = bundle.object(forInfoDictionaryKey: "OrbitalLabCatalogURL") as? String
        let resourceURL = Self.bundledURL(bundle)
        root = [developmentURL, buildURL, resourceURL, "https://orbital-lab-feed.netlify.app"].compactMap { value -> URL? in
            guard let value, let url = URL(string: value), url.host != nil, url.user == nil, url.password == nil else { return nil }
            if url.scheme == "https" { return url }
            #if DEBUG
            if url.scheme == "http", ["localhost", "127.0.0.1"].contains(url.host ?? "") { return url }
            #endif
            return nil
        }.first
    }

    private static func bundledURL(_ bundle: Bundle) -> String? {
        let url = bundle.url(forResource: "orbital-catalog-host", withExtension: "txt")
            ?? bundle.url(forResource: "orbital-catalog-host", withExtension: "txt", subdirectory: "Networking")
        guard let url, let value = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let address = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return address.isEmpty ? nil : address
    }

    func catalog() throws -> URL {
        guard let root else { throw ApogeeNetworkError.invalidURL }
        return root.appending(path: "api/catalog")
    }

    var privacyURL: URL? { root?.appending(path: "privacy") }

    func stream(revision: String?) throws -> URL {
        guard let root,
              var components = URLComponents(url: root.appending(path: "api/stream"), resolvingAgainstBaseURL: false)
        else { throw ApogeeNetworkError.invalidURL }
        components.scheme = root.scheme == "https" ? "wss" : "ws"
        components.queryItems = revision.map { [URLQueryItem(name: "revision", value: $0)] }
        guard let url = components.url else { throw ApogeeNetworkError.invalidURL }
        return url
    }
}

struct ApogeeCatalogMessage: Decodable {
    let type: Kind
    let catalog: ApogeeCatalogDocument?
    let protocolVersion: Int?
    let message: String?

    enum Kind: String, Decodable {
        case ready
        case catalog
        case heartbeat
        case notModified
        case error
    }
}

struct ApogeeCatalogCommand: Encodable {
    let type: String
    var revision: String?
}

struct ApogeeCatalogTransport {
    private let session: URLSession
    private let address: ApogeeCatalogAddress
    private let maximumPayload = 768 * 1024

    var privacyURL: URL? { address.privacyURL }

    init(address: ApogeeCatalogAddress = .init()) {
        self.address = address
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .useProtocolCachePolicy
        configuration.timeoutIntervalForRequest = 14
        configuration.timeoutIntervalForResource = 60 * 60
        session = URLSession(configuration: configuration)
    }

    func hostedCatalog() async throws -> ApogeeCatalogDocument {
        var request = URLRequest(url: try address.catalog(), cachePolicy: .useProtocolCachePolicy, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try decodeCatalog(await data(for: request))
    }

    func publicFeed(_ feed: ApogeePublicFeed, at date: Date) async throws -> ApogeeCatalogFeed {
        try feed.decode(await data(for: feed.request()), at: date)
    }

    func lookupPublicObject(_ number: Int) async throws -> ZenithObject {
        let feed = ApogeePublicFeed.lookup(number)
        do {
            let fetched = try await publicFeed(feed, at: .now)
            guard let record = fetched.records.first(where: { $0.catalogNumber == number }),
                  let object = record.orbitalObject(category: ApogeeNoradIdentifier.category(for: record), source: fetched.provider)
            else { throw ApogeeLookupFailure.missing }
            return object
        } catch ApogeeNetworkError.requestRejected(404) {
            throw ApogeeLookupFailure.missing
        } catch ApogeeNetworkError.unexpectedPayload {
            throw ApogeeLookupFailure.missing
        } catch let failure as ApogeeLookupFailure {
            throw failure
        } catch {
            throw ApogeeLookupFailure.offline
        }
    }

    func socket(revision: String?) throws -> URLSessionWebSocketTask {
        let url = try address.stream(revision: revision)
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        let task = session.webSocketTask(with: request)
        task.maximumMessageSize = maximumPayload
        return task
    }

    func receive(from socket: URLSessionWebSocketTask) async throws -> ApogeeCatalogMessage {
        let frame = try await socket.receive()
        let data: Data
        switch frame {
        case let .string(text): data = Data(text.utf8)
        case let .data(bytes): data = bytes
        @unknown default: throw ApogeeNetworkError.unexpectedPayload
        }
        guard data.count <= maximumPayload else { throw ApogeeNetworkError.excessivePayload }
        return try JSONDecoder().decode(ApogeeCatalogMessage.self, from: data)
    }

    func requestRefresh(from socket: URLSessionWebSocketTask, revision: String?) async throws {
        let command = ApogeeCatalogCommand(type: "refresh", revision: revision)
        let data = try JSONEncoder().encode(command)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }

    private func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ApogeeNetworkError.unexpectedPayload }
        guard (200 ..< 300).contains(http.statusCode) else { throw ApogeeNetworkError.requestRejected(http.statusCode) }
        guard data.count <= maximumPayload else { throw ApogeeNetworkError.excessivePayload }
        return data
    }

    private func decodeCatalog(_ data: Data) throws -> ApogeeCatalogDocument {
        let catalog = try JSONDecoder().decode(ApogeeCatalogDocument.self, from: data)
        guard catalog.isValid else { throw ApogeeNetworkError.unexpectedPayload }
        return catalog
    }
}

struct ApogeeCatalogStorage {
    let bundle: Bundle
    private let cacheFilename = "orbital-catalog-v1.json"
    private let additionalFilename = "orbital-catalog-lookup-v1.json"
    private let fileManager = FileManager.default

    init(bundle: Bundle = .main) {
        self.bundle = bundle
    }

    func loadBundled() -> ApogeeCatalogDocument? {
        let resource = bundle.url(forResource: "orbital-catalog-snapshot", withExtension: "json")
        let knownFolder = bundle.url(forResource: "orbital-catalog-snapshot", withExtension: "json", subdirectory: "Networking")
        return read(resource ?? knownFolder)
    }

    func loadSaved() -> ApogeeCatalogDocument? {
        read(try? cacheURL())
    }

    func save(_ document: ApogeeCatalogDocument) throws {
        let url = try cacheURL()
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(document).write(to: url, options: .atomic)
    }

    func loadAdded() -> [ZenithObject] {
        guard let url = try? applicationSupportURL(), let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([ZenithObject].self, from: data) else { return [] }
        var seen: Set<String> = []
        return entries.filter { $0.catalogNumber != nil && seen.insert($0.id).inserted }
    }

    func saveAdded(_ objects: [ZenithObject]) throws {
        let url = try applicationSupportURL()
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(objects).write(to: url, options: .atomic)
    }

    private func read(_ url: URL?) -> ApogeeCatalogDocument? {
        guard let url, let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(ApogeeCatalogDocument.self, from: data), decoded.isValid
        else { return nil }
        return decoded
    }

    private func cacheURL() throws -> URL {
        try fileManager.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "OrbitalLab", directoryHint: .isDirectory)
            .appending(path: cacheFilename)
    }

    private func applicationSupportURL() throws -> URL {
        try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "OrbitalLab", directoryHint: .isDirectory)
            .appending(path: additionalFilename)
    }
}

struct ApogeeReconnectSchedule {
    private var failures = 0

    mutating func reset() {
        failures = 0
    }

    mutating func next() -> Duration {
        let base = [2.0, 5.0, 12.0, 30.0, 60.0, 150.0, 300.0]
        let delay = base[min(failures, base.count - 1)]
        failures = min(failures + 1, base.count)
        return .seconds(delay * Double.random(in: 0.85 ... 1.15))
    }
}
