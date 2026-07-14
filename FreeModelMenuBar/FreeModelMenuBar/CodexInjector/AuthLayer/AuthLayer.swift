import Foundation

/// Auth 层对外门面。
/// 责任：加载 auth-state.json 中保存的账号元数据（账号列表、激活账号 ID）。
public actor AuthLayer {
    public struct Account: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        public var label: String
        public var providerID: String?
        public var createdAt: Date

        public init(
            id: String = UUID().uuidString,
            label: String,
            providerID: String? = nil,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.label = label
            self.providerID = providerID
            self.createdAt = createdAt
        }
    }

    public struct State: Codable, Equatable, Sendable {
        public var accounts: [Account]
        public var activeAccountID: String?

        public init(accounts: [Account] = [], activeAccountID: String? = nil) {
            self.accounts = accounts
            self.activeAccountID = activeAccountID
        }
    }

    private let stateStore: StateStore

    public init(stateStore: StateStore = StateStore()) {
        self.stateStore = stateStore
    }

    public func currentState() throws -> State {
        try stateStore.load()
    }
}

/// Auth 层的元数据（账号列表、激活账号 ID）持久化。
/// 落到 `~/Library/Application Support/CodexInjector/auth-state.json`，
/// 跟 `~/.codex/auth.json`（凭据）严格分离——元数据不污染 Codex 自己的配置目录。
public struct StateStore {
    public let fileURL: URL

    public init(fileURL: URL = StateStore.defaultLocation()) {
        self.fileURL = fileURL
    }

    public static func defaultLocation() -> URL {
        let appSupport = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("CodexInjector", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("auth-state.json")
    }

    public func load() throws -> AuthLayer.State {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else {
            return AuthLayer.State()
        }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder.iso8601.decode(AuthLayer.State.self, from: data)
    }

    public func save(_ state: AuthLayer.State) throws {
        let data = try JSONEncoder.iso8601.encode(state)
        try FileSystemSupport.atomicWrite(data: data, to: fileURL)
    }
}
