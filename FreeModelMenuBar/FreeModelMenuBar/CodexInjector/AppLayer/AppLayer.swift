import Foundation
import Combine

// MARK: - 注入配置模型

/// 一条注入配置。把"激活时希望写入 ~/.codex/auth.json + config.toml 的内容"完整存下来。
public struct InjectionConfiguration: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case official
        case thirdParty
    }
    public var id: String
    public var label: String
    public var kind: Kind
    public var providerID: String
    public var authJSON: String
    public var configTOML: String
    public var createdAt: Date
    public var updatedAt: Date
    public init(
        id: String = UUID().uuidString,
        label: String,
        kind: Kind,
        providerID: String = "",
        authJSON: String = "",
        configTOML: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.label = label
        self.kind = kind
        self.providerID = providerID
        self.authJSON = authJSON
        self.configTOML = configTOML
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct ActiveInjectionInfo: Codable, Equatable, Sendable {
    public var configurationID: String
    public var activatedAt: Date
    public init(configurationID: String, activatedAt: Date = Date()) {
        self.configurationID = configurationID
        self.activatedAt = activatedAt
    }
}

public struct InjectionConfigStore {
    public struct Snapshot: Codable, Equatable, Sendable {
        public var configurations: [InjectionConfiguration]
        public var activeConfigurationID: String?
        public var activeActivatedAt: Date?
        public init(
            configurations: [InjectionConfiguration] = [],
            activeConfigurationID: String? = nil,
            activeActivatedAt: Date? = nil
        ) {
            self.configurations = configurations
            self.activeConfigurationID = activeConfigurationID
            self.activeActivatedAt = activeActivatedAt
        }
    }
    public let fileURL: URL
    public init(fileURL: URL = InjectionConfigStore.defaultLocation()) {
        self.fileURL = fileURL
    }
    public static func defaultLocation() -> URL {
        let appSupport = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("CodexInjector", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("injection-configs.json")
    }
    public func load() throws -> Snapshot {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return Snapshot() }
        let data = try Data(contentsOf: fileURL)
        return try JSONDecoder.iso8601.decode(Snapshot.self, from: data)
    }
    public func save(_ snapshot: Snapshot) throws {
        let data = try JSONEncoder.iso8601.encode(snapshot)
        try FileSystemSupport.atomicWrite(data: data, to: fileURL)
    }
}

@MainActor
public final class AppLayer: ObservableObject {
    public static let shared = AppLayer()

    private let injectionStore: InjectionConfigStore
    private let codexHome: URL

    // MARK: - 文件同步（激活后内核事件驱动）
    private var syncSourceConfig: DispatchSourceFileSystemObject?
    private var syncSourceAuth: DispatchSourceFileSystemObject?

    @Published public private(set) var injectionConfigurations: [InjectionConfiguration] = []
    @Published public private(set) var activeInjection: ActiveInjectionInfo?

    public init(
        injectionStore: InjectionConfigStore = InjectionConfigStore(),
        codexHome: URL? = nil
    ) {
        self.codexHome = codexHome ?? CodexHomeLocator.resolve()
        self.injectionStore = injectionStore
        if let stored = try? injectionStore.load() {
            self.injectionConfigurations = stored.configurations
            self.activeInjection = stored.activeConfigurationID.flatMap { id in
                ActiveInjectionInfo(configurationID: id, activatedAt: stored.activeActivatedAt ?? Date())
            }
        }
    }

    // MARK: - 注入配置 CRUD

    public func addEmptyThirdPartyConfiguration(label: String, providerID: String) {
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedProvider = providerID.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = trimmedLabel.isEmpty ? "第三方 \(shortNow())" : trimmedLabel
        let finalProvider = trimmedProvider.isEmpty ? "custom-\(shortNow())" : trimmedProvider
        let emptyAuth = "{\n  \n}"
        let emptyTOML = "# 在此编辑 config.toml 完整内容。\n# 激活时会原子写入 ~/.codex/config.toml。\n\n"
        let cfg = InjectionConfiguration(
            label: finalLabel,
            kind: .thirdParty,
            providerID: finalProvider,
            authJSON: emptyAuth,
            configTOML: emptyTOML
        )
        injectionConfigurations.append(cfg)
        persistInjectionState()
    }

    public func prepareOfficialLoginSession(label: String) {
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalLabel = trimmedLabel.isEmpty ? "官方 ChatGPT \(shortNow())" : trimmedLabel
        do {
            let authURL = codexHome.appendingPathComponent("auth.json")
            let fm = FileManager.default
            if fm.fileExists(atPath: authURL.path) {
                try fm.removeItem(at: authURL)
            }
            let cfg = InjectionConfiguration(
                label: finalLabel,
                kind: .official,
                providerID: "openai",
                authJSON: "{\n  \n}",
                configTOML: "# 走 OpenAI 官方路由：不需要 model_provider 字段。\n# 在此仅保留你希望保留的非注入配置。\n"
            )
            injectionConfigurations.append(cfg)
            persistInjectionState()
        } catch {
            // 删除 auth.json 失败时不阻塞创建配置
        }
    }

    public func captureCurrentCodexState(into configurationID: String) {
        guard let idx = injectionConfigurations.firstIndex(where: { $0.id == configurationID }) else { return }
        let authText = (try? readCurrentAuthJSONText()) ?? injectionConfigurations[idx].authJSON
        let tomlText = (try? readCurrentConfigTOMLText()) ?? injectionConfigurations[idx].configTOML
        injectionConfigurations[idx].authJSON = authText
        injectionConfigurations[idx].configTOML = tomlText
        injectionConfigurations[idx].updatedAt = Date()
        persistInjectionState()
    }

    public func updateConfiguration(_ updated: InjectionConfiguration) {
        guard let idx = injectionConfigurations.firstIndex(where: { $0.id == updated.id }) else { return }
        var copy = updated
        copy.updatedAt = Date()
        injectionConfigurations[idx] = copy
        persistInjectionState()
    }

    public func deleteConfiguration(id: String) {
        injectionConfigurations.removeAll { $0.id == id }
        if activeInjection?.configurationID == id {
            activeInjection = nil
        }
        persistInjectionState()
    }

    public func moveConfiguration(fromOffsets source: IndexSet, toOffset destination: Int) {
        injectionConfigurations.move(fromOffsets: source, toOffset: destination)
        persistInjectionState()
    }


    public func activateConfiguration(id: String) {
        guard let cfg = injectionConfigurations.first(where: { $0.id == id }) else { return }
        do {
            try writeAuthJSON(cfg.authJSON)
            let sanitizedTOML = Self.sanitizeConfigTOML(cfg.configTOML)
            try writeConfigTOML(sanitizedTOML)
            activeInjection = ActiveInjectionInfo(configurationID: id)
            persistInjectionState()
            startSyncWatching()
        } catch {
            print("[AppLayer] activateConfiguration 失败: \(error)")
            // 激活失败：文件写入错误。activeInjection 保持不变。
        }
    }
    public func deactivate() {
        do {
            stopSyncWatching()
            try deleteCodexStateFiles()
            activeInjection = nil
            persistInjectionState()
        } catch {
            print("[AppLayer] deactivate 失败: \(error)")
            // 停用失败：文件删除错误。activeInjection 保持不变。
        }
    }

    private func startSyncWatching() {
        stopSyncWatching()

        let configURL = codexHome.appendingPathComponent("config.toml")
        let authURL = codexHome.appendingPathComponent("auth.json")

        syncSourceConfig = startWatchingFile(at: configURL) { [weak self] in
            Task { [weak self] in await self?.syncFileFromDisk(url: configURL, isAuth: false) }
        }
        syncSourceAuth = startWatchingFile(at: authURL) { [weak self] in
            Task { [weak self] in await self?.syncFileFromDisk(url: authURL, isAuth: true) }
        }
    }

    /// 停止所有文件监听。
    private func stopSyncWatching() {
        syncSourceConfig?.cancel()
        syncSourceConfig = nil
        syncSourceAuth?.cancel()
        syncSourceAuth = nil
    }

    /// 为指定路径创建 DispatchSource 文件监听。
    /// 同时监听 write/extend（直接写入）和 rename/delete（原子写入 temp→rename）。
    /// 原子写入场景下，rename 后旧 fd 失效，但同步逻辑仍能通过 path-based 读取新文件。
    private func startWatchingFile(at url: URL, onChange: @escaping @Sendable () -> Void) -> DispatchSourceFileSystemObject? {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .extend, .rename, .delete],
            queue: DispatchQueue.global(qos: .utility)
        )
        src.setEventHandler { onChange() }
        src.setCancelHandler { close(fd) }
        src.resume()
        return src
    }

    /// 从磁盘读取文件内容，如与当前激活 snapshot 不同则更新。
    /// 从全局队列调用，通过 Task @MainActor 安全写入 @Published 属性。
    private func syncFileFromDisk(url: URL, isAuth: Bool) {
        guard let newContent = try? String(contentsOf: url, encoding: .utf8) else { return }
        Task { @MainActor [weak self] in
            guard let self,
                  let active = self.activeInjection,
                  let idx = self.injectionConfigurations.firstIndex(where: { $0.id == active.configurationID })
            else { return }

            let current = isAuth
                ? self.injectionConfigurations[idx].authJSON
                : self.injectionConfigurations[idx].configTOML

            if newContent != current {
                if isAuth {
                    self.injectionConfigurations[idx].authJSON = newContent
                } else {
                    self.injectionConfigurations[idx].configTOML = newContent
                }
                self.injectionConfigurations[idx].updatedAt = Date()
                self.persistInjectionState()
            }
        }
    }

    // MARK: - 私有辅助

    private func persistInjectionState() {
        var snap = InjectionConfigStore.Snapshot()
        snap.configurations = injectionConfigurations
        snap.activeConfigurationID = activeInjection?.configurationID
        snap.activeActivatedAt = activeInjection?.activatedAt
        do {
            try injectionStore.save(snap)
        } catch {
            print("[AppLayer] persistInjectionState 持久化失败: \(error)")
        }
    }

    private func readCurrentAuthJSONText() throws -> String {
        let url = codexHome.appendingPathComponent("auth.json")
        if !FileManager.default.fileExists(atPath: url.path) { return "{\n  \n}" }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func readCurrentConfigTOMLText() throws -> String {
        let url = codexHome.appendingPathComponent("config.toml")
        if !FileManager.default.fileExists(atPath: url.path) { return "" }
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func writeAuthJSON(_ text: String) throws {
        let url = codexHome.appendingPathComponent("auth.json")
        try FileManager.default.createDirectory(at: codexHome, withIntermediateDirectories: true)
        let data = Data(text.utf8)
        try FileSystemSupport.atomicWrite(data: data, to: url)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func writeConfigTOML(_ text: String) throws {
        let url = codexHome.appendingPathComponent("config.toml")
        try FileManager.default.createDirectory(at: codexHome, withIntermediateDirectories: true)
        let data = Data(text.utf8)
        try FileSystemSupport.atomicWrite(data: data, to: url)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// 直接删除 ~/codexHome/auth.json 和 config.toml。两个文件都不存在了。
    /// 注意：哪怕当前没有 activeInjection，也允许调用——用户可能想"恢复出厂"。
    private func deleteCodexStateFiles() throws {
        let fm = FileManager.default
        let authURL = codexHome.appendingPathComponent("auth.json")
        let configURL = codexHome.appendingPathComponent("config.toml")
        var firstError: Error?
        for url in [authURL, configURL] {
            if fm.fileExists(atPath: url.path) {
                do {
                    try fm.removeItem(at: url)
                } catch {
                    if firstError == nil { firstError = error }
                }
            }
        }
        if let firstError { throw firstError }
    }

    // MARK: - TOML 校正

    /// 在写入 config.toml 之前，自动修正常见的结构错误：
    /// 1. 把误放在 [model_providers.*] 段落内部的根级配置键移回文件顶部（第一个 section header 之前）。
    /// 2. 去除重复的 [model_providers.*] 段落（保留第一个，丢弃后续重复的）。
    private static func sanitizeConfigTOML(_ toml: String) -> String {
        let rootKeyPrefixes: Set<String> = [
            "model_reasoning_effort", "model_reasoning_summary", "model_verbosity",
            "personality", "approval_policy", "approvals_reviewer",
            "sandbox_mode", "model_provider", "model ", "disable_response_storage",
            "experimental_bearer_token", "notify ",
        ]
        let lines = toml.components(separatedBy: "\n")
        var inProvider = false
        var misplaced: [(idx: Int, content: String)] = []
        var seenProviderHeaders: Set<String> = []
        var duplicateRanges: [(start: Int, end: Int)] = []
        var dupStart: Int? = nil

        for (i, line) in lines.enumerated() {
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("[model_providers.") {
                if seenProviderHeaders.contains(s) {
                    // 重复段落开始
                    dupStart = i
                } else {
                    seenProviderHeaders.insert(s)
                }
                inProvider = true
                continue
            }
            // 任何其它 section header（含 [table] 与 [[array-of-tables]]）都退出 provider 段
            if s.hasPrefix("[") {
                if let start = dupStart {
                    duplicateRanges.append((start, i))
                    dupStart = nil
                }
                inProvider = false
                continue
            }
            if inProvider {
                for prefix in rootKeyPrefixes {
                    let p = prefix.hasSuffix(" ") ? prefix : prefix + " "
                    if s.hasPrefix(p) || s.hasPrefix(prefix + "=") || s == prefix {
                        misplaced.append((i, s))
                        break
                    }
                }
            }
        }
        if let start = dupStart {
            duplicateRanges.append((start, lines.count))
        }

        // 如果没有问题，直接返回原文本
        if misplaced.isEmpty && duplicateRanges.isEmpty {
            return toml
        }

        // 标记需要删除的行索引
        var skipIndices = Set<Int>()
        for m in misplaced { skipIndices.insert(m.idx) }
        for range in duplicateRanges {
            for i in range.start..<range.end { skipIndices.insert(i) }
        }

        // 提取错位的键
        var extractedKeys: [String] = []
        for m in misplaced {
            extractedKeys.append(m.content)
        }

        // 重建行列表
        var newLines: [String] = []
        for (i, line) in lines.enumerated() {
            if !skipIndices.contains(i) {
                newLines.append(line)
            }
        }

        // 在第一个 section header 前插入提取的根级键
        var insertPos = newLines.count
        for (i, line) in newLines.enumerated() {
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("[") {
                insertPos = i
                break
            }
        }
        if !extractedKeys.isEmpty {
            newLines.insert(contentsOf: extractedKeys, at: insertPos)
            newLines.insert("", at: insertPos)
        }

        return newLines.joined(separator: "\n")
    }
}
