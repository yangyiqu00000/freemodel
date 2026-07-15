//
//  BalanceManager.swift
//  FreeModelMenuBar
//
//  负责 API 调用、余额查询、定时刷新
//

import Foundation
import SwiftUI

// MARK: - 余额管理器

@MainActor
class BalanceManager: ObservableObject {
    // MARK: - Published Properties

    @Published var balanceInfo: BalanceInfo?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var lastRefreshDate: Date?
    @Published var refreshInterval: TimeInterval = 300 // 默认5分钟刷新一次

    // MARK: - Private Properties

    private var refreshTimer: Timer?
    private let accountManager: AccountManager

    // MARK: - API Key 管理

    /// 从当前账号读取 API Key（通过 Keychain）
    var apiKey: String? {
        get {
            guard let activeID = accountManager.activeAccountID else { return nil }
            return accountManager.resolveAPIKey(for: activeID)
        }
        set {
            guard let activeAccount = accountManager.activeAccount else { return }
            accountManager.updateAPIKey(newValue, for: activeAccount.id)
        }
    }

    /// 是否已配置 API Key。避免在启动和菜单渲染时直接读取 Keychain。
    var isConfigured: Bool {
        accountManager.activeAccount?.hasAPIKey ?? false
    }

    /// 当前账号是否配置了余额查询端点
    var hasBalanceQuery: Bool {
        accountManager.activeAccount?.hasBalanceQuery ?? false
    }

    // MARK: - 初始化

    init(accountManager: AccountManager) {
        self.accountManager = accountManager
        self.balanceInfo = accountManager.activeAccount?.lastBalance
        self.lastRefreshDate = accountManager.activeAccount?.lastRefreshDate
        self.refreshInterval = accountManager.activeAccount?.refreshInterval ?? 300

        // 只在已配置 API Key 且有余额查询端点时自动刷新。
        if isConfigured && hasBalanceQuery {
            Task {
                await fetchBalance()
            }
        }
        startAutoRefresh()
    }

    deinit {
        refreshTimer?.invalidate()
    }

    // MARK: - 定时刷新

    func startAutoRefresh() {
        // 仅当已配置 API Key 且账号拥有余额查询端点时才定时刷新，避免无意义的空转。
        guard isConfigured, hasBalanceQuery else {
            stopAutoRefresh()
            return
        }
        stopAutoRefresh()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.fetchBalance()
            }
        }
    }

    private func stopAutoRefresh() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    func updateRefreshInterval(_ interval: TimeInterval) {
        refreshInterval = interval
        if let activeAccount = accountManager.activeAccount {
            accountManager.updateRefreshInterval(interval, for: activeAccount.id)
        }
        if refreshTimer != nil {
            startAutoRefresh()
        }
    }

    // MARK: - API 调用

    /// 查询余额 - 使用 API Key + 用户配置的 balanceQueryURL
    func fetchBalance() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        guard let account = accountManager.activeAccount else {
            self.balanceInfo = nil
            self.lastRefreshDate = nil
            self.errorMessage = "请先在设置中添加账号"
            return
        }

        // 未配置余额查询端点，跳过查询
        guard let endpoint = account.balanceQueryURL, !endpoint.isEmpty else {
            self.balanceInfo = nil
            self.lastRefreshDate = nil
            return
        }

        guard let apiKey = apiKey, !apiKey.isEmpty else {
            self.balanceInfo = account.lastBalance
            self.lastRefreshDate = account.lastRefreshDate
            self.errorMessage = "请先在设置中配置 API Key"
            return
        }

        do {
            let result = try await queryEndpoint(endpoint, apiKey: apiKey, apiBaseURL: account.apiBaseURL)
            accountManager.updateBalance(result, for: account.id)
            self.balanceInfo = result
            self.lastRefreshDate = result.lastUpdated
        } catch {
            self.balanceInfo = account.lastBalance
            self.lastRefreshDate = account.lastRefreshDate
            self.errorMessage = (error as? FreeModelError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// 验证 API Key 是否有效（通过 /v1/models 端点）
    func validateAPIKey(_ key: String) async -> Result<Void, FreeModelError> {
        do {
            let baseURL = accountManager.activeAccount?.apiBaseURL ?? "https://api.freemodel.dev"
            try await queryModelsEndpoint(apiKey: key, apiBaseURL: baseURL)
            return .success(())
        } catch let error as FreeModelError {
            return .failure(error)
        } catch {
            return .failure(.networkError(error))
        }
    }

    func syncFromActiveAccount() {
        balanceInfo = accountManager.activeAccount?.lastBalance
        lastRefreshDate = accountManager.activeAccount?.lastRefreshDate
        errorMessage = nil
        if let account = accountManager.activeAccount {
            refreshInterval = account.refreshInterval
            startAutoRefresh()
        }
    }

    /// 查询单个端点
    private func queryEndpoint(_ endpoint: String, apiKey: String, apiBaseURL: String) async throws -> BalanceInfo {
        guard let url = makeEndpointURL(apiBaseURL: apiBaseURL, endpoint: endpoint) else {
            throw FreeModelError.invalidResponse
        }

        let request = Self.makeAuthorizedRequest(url: url, apiKey: apiKey, acceptJSON: true)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw FreeModelError.invalidResponse
        }

        switch httpResponse.statusCode {
        case 200...299:
            break
        case 401, 403:
            throw FreeModelError.invalidAPIKey
        case 402:
            throw FreeModelError.serverError(402, "账户需要验证或充值")
        case 429:
            throw FreeModelError.serverError(429, "请求过于频繁，请稍后再试")
        default:
            let message = String(data: data, encoding: .utf8) ?? "未知错误"
            throw FreeModelError.serverError(httpResponse.statusCode, message)
        }

        // 尝试解析余额数据
        return try BalanceResponseParser.parseBalanceResponse(data, endpoint: endpoint)
    }

    /// 查询 models 端点（用于验证 API Key）
    private func queryModelsEndpoint(apiKey: String, apiBaseURL: String) async throws {
        guard let url = makeEndpointURL(apiBaseURL: apiBaseURL, endpoint: "/v1/models") else {
            throw FreeModelError.invalidResponse
        }

        let request = Self.makeAuthorizedRequest(url: url, apiKey: apiKey, acceptJSON: false)

        let (_, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw FreeModelError.invalidResponse
        }

        switch httpResponse.statusCode {
        case 200...299:
            return
        case 401, 403:
            throw FreeModelError.invalidAPIKey
        default:
            throw FreeModelError.serverError(httpResponse.statusCode, "验证失败")
        }
    }

    /// 构造带 Bearer Token 的 GET 请求。统一 timeout 与 header。
    private static func makeAuthorizedRequest(url: URL, apiKey: String, acceptJSON: Bool) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        if acceptJSON {
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }
        request.timeoutInterval = 15
        return request
    }

    private func makeEndpointURL(apiBaseURL: String, endpoint: String) -> URL? {
        // 如果 endpoint 已经是完整 URL，直接使用
        if endpoint.hasPrefix("http://") || endpoint.hasPrefix("https://") {
            return URL(string: endpoint)
        }

        var base = apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") {
            base.removeLast()
        }

        let path = endpoint.hasPrefix("/") ? endpoint : "/\(endpoint)"
        let lowerBase = base.lowercased()

        if lowerBase.contains("api.deepseek.com"), path == "/user/balance" {
            base = base.replacingOccurrences(of: #"/v1$"#, with: "", options: .regularExpression)
        }

        if base.hasSuffix("/v1"), path.hasPrefix("/v1/") {
            return URL(string: base + String(path.dropFirst(3)))
        }

        return URL(string: base + path)
    }

}
