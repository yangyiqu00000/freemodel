import Foundation

/// Config 层对外门面。
/// 责任：
///   - 加载 `~/.codex/config.toml` 快照（model_provider / model / providers 列表）
public actor ConfigLayer {
    public struct Snapshot: Equatable, Sendable {
        public var modelProvider: String?
        public var model: String?
        public var requiresOpenAIAuth: Bool?
        public var providers: [String]

        public init(
            modelProvider: String? = nil,
            model: String? = nil,
            requiresOpenAIAuth: Bool? = nil,
            providers: [String] = []
        ) {
            self.modelProvider = modelProvider
            self.model = model
            self.requiresOpenAIAuth = requiresOpenAIAuth
            self.providers = providers
        }
    }

    private let file: CodexConfigFile

    public init(file: CodexConfigFile = .defaultLocation()) {
        self.file = file
    }

    public func currentSnapshot() throws -> Snapshot {
        let table = try file.loadTable()
        return Snapshot(
            modelProvider: table["model_provider"]?.stringValue,
            model: table["model"]?.stringValue,
            requiresOpenAIAuth: table["requires_openai_auth"]?.boolValue,
            providers: extractProviderIDs(from: table)
        )
    }

    private func extractProviderIDs(from table: TOMLTable) -> [String] {
        guard let providers = table["model_providers"]?.tableValue else { return [] }
        return providers.keys.sorted()
    }
}
