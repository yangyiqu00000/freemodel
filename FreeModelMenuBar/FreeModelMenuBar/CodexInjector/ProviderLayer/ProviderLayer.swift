import Foundation

/// Provider 层对外门面。
/// 责任：
///   - 管理用户自定义 provider 列表
///   - 设置"当前激活 provider"
///   - 把当前激活 provider 序列化成 Codex config.toml 期望的 `model_providers` 块
public actor ProviderLayer {
    public typealias Catalog = ProviderCatalogStore.Catalog

    private let store: ProviderCatalogStore

    public init(store: ProviderCatalogStore = ProviderCatalogStore()) {
        self.store = store
    }

    public func currentCatalog() throws -> Catalog {
        try store.load()
    }
}