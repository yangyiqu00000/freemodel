import SwiftUI

struct AccountSettingsView: View {
    let accountID: UUID
    @ObservedObject var accountManager: AccountManager
    @ObservedObject var balanceManager: BalanceManager
    @ObservedObject var routerManager: RouterManager
    @Binding var pendingScrollToAPIKey: Bool

    private var account: ProviderAccount? {
        accountManager.account(id: accountID)
    }

    @State private var renameText: String = ""
    @State private var initialDisplayName: String = ""

    // renameText 修剪后值，body 内多次复用避免重复 trimmingCharacters 扫描
    private var trimmedRenameText: String {
        renameText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private enum ApiKeyStatus: Equatable {
        case empty, unsaved, testing, verified, failed(String), saved

        // 用户编辑输入时调用：若当前是已验证/已保存，则回到未保存状态（TextField/SecureField 4 处共用）
        mutating func markUnsavedIfPersisted() {
            switch self {
            case .verified, .saved:
                self = .unsaved
            default:
                break
            }
        }
    }
    @State private var apiKeyStatus: ApiKeyStatus = .empty
    @State private var apiKeyInput: String = ""
    @State private var showAPIKey: Bool = false
    @State private var isTesting: Bool = false
    @State private var balanceQueryURLInput: String = ""
    @State private var initialBalanceQueryURL: String = ""
    @State private var selectedRefreshInterval: TimeInterval = 300
    @State private var apiBaseURLInput: String = ""
    @State private var initialAPIBaseURL: String = ""

    private let refreshOptions: [(String, TimeInterval)] = [
        ("1 分钟", 60),
        ("5 分钟", 300),
        ("10 分钟", 600),
        ("30 分钟", 1800),
        ("1 小时", 3600)
    ]

    @ViewBuilder
    var body: some View {
        header
            .onAppear(perform: loadFromAccount)
            .onChange(of: accountID) { _ in loadFromAccount() }

        if let account {
            accountContent(account)
        }
    }

    @ViewBuilder
    private func accountContent(_ account: ProviderAccount) -> some View {
        sectionHeader("账号", systemImage: "person.text.rectangle", statusColor: accountHeaderStatusColor(account))
        sectionVStack {
            accountDetails(account)
        }

        sectionDivider()

        sectionHeader("连接", systemImage: "link", statusColor: connectionHeaderStatusColor(account))
        sectionVStack {
            apiBaseURLSection(account)
            apiKeySection(account)
            balanceQueryURLSection(account)
        }

        sectionDivider()

        sectionHeader("路由", systemImage: "arrow.triangle.2.circlepath.circle", statusColor: routerManager.status.statusColor)
        RouterSettingsView(
            accountID: accountID,
            accountManager: accountManager,
            routerManager: routerManager,
            pendingScrollToAPIKey: $pendingScrollToAPIKey
        )
    }

    private var header: some View {
        navHeader(
            icon: "gearshape.fill",
            tint: .blue,
            title: "FreeModel 设置",
            subtitle: headerSubtitle,
            dotColor: routerManager.status.statusColor
        )
    }

    private var headerSubtitle: String {
        let count = accountManager.accounts.count
        return count == 0 ? "无账号" : "\(count) 个账号"
    }

    private func accountDetails(_ account: ProviderAccount) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("账号信息", systemImage: "person.text.rectangle")
                .font(.headline)

            HStack {
                TextField("账号名称", text: $renameText)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: .infinity)
                    .onSubmit {
                        if commitRename(input: renameText, accountID: account.id) {
                            initialDisplayName = trimmedRenameText
                        }
                    }
                Button("重命名") {
                    if commitRename(input: renameText, accountID: account.id) {
                        initialDisplayName = trimmedRenameText
                    }
                }
                .disabled(trimmedRenameText.isEmpty)
                if trimmedRenameText != initialDisplayName
                    && !trimmedRenameText.isEmpty {
                    HStack(spacing: Spacing.tight) {
                        Image(systemName: "circle.dashed")
                            .foregroundStyle(.orange)
                        Text("未保存")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                    .help("尚未保存，点「重命名」或按回车提交")
                }
            }
            HStack(spacing: Spacing.standard) {
                tag("平台: \(account.displayProviderName)", systemImage: "server.rack")
                if account.hasAPIKey {
                    tag("已保存 API Key", systemImage: "key.fill")
                }
                if account.hasBalanceQuery {
                    tag("已配置余额查询", systemImage: "magnifyingglass.circle.fill")
                }
            }
        }
        .sectionPanel()
    }

    private func balanceQueryURLSection(_ account: ProviderAccount) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("余额查询端点", systemImage: "magnifyingglass.circle.fill")
                .font(.headline)

            Text("填入 API 余额查询端点路径（如 /user/balance 或 /api/v1/auth/key），保存后将自动通过 API Key 查询余额。留空则不查询余额。")
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: Spacing.tight) {
                    Text("余额查询 URL")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if balanceQueryURLInput.trimmingCharacters(in: .whitespacesAndNewlines) != initialBalanceQueryURL {
                        Image(systemName: "circle.dashed")
                            .foregroundStyle(.orange)
                            .imageScale(.small)
                        Text("未保存")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                TextField("如: /user/balance", text: $balanceQueryURLInput)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: Spacing.relaxed) {
                Button("保存") {
                    let trimmed = balanceQueryURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    accountManager.updateBalanceQueryURL(trimmed.isEmpty ? nil : trimmed, for: account.id)
                    initialBalanceQueryURL = balanceQueryURLInput
                    if !trimmed.isEmpty {
                        Task { await balanceManager.fetchBalance() }
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .uniformButtonHeight()

                if account.hasBalanceQuery {
                    Button("刷新余额") {
                        Task { await balanceManager.fetchBalance() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .uniformButtonHeight()
                    .disabled(balanceManager.isLoading)

                    Button(role: .destructive) {
                        accountManager.updateBalanceQueryURL(nil, for: account.id)
                        accountManager.clearBalance(for: account.id)
                        balanceManager.syncFromActiveAccount()
                        balanceQueryURLInput = ""
                        initialBalanceQueryURL = ""
                    } label: {
                        Text("清除")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
                    .uniformButtonHeight()
                    .tint(.red)
                }
            }

            if account.hasBalanceQuery {
                VStack(alignment: .leading, spacing: 6) {
                    Text("自动刷新频率")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("刷新频率", selection: $selectedRefreshInterval) {
                        ForEach(refreshOptions, id: \.1) { label, interval in
                            Text(label).tag(interval)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: selectedRefreshInterval) { newValue in
                        accountManager.updateRefreshInterval(newValue, for: account.id)
                    }
                }
            }

            if let balance = account.lastBalance {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    HStack {
                        if balance.isLow {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                                .help("剩余额度不足 5.0")
                        }
                        Text("上次余额")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(balance.remainingFormatted)
                            .fontWeight(.semibold)
                            .foregroundStyle(balance.isLow ? .orange : .green)
                    }
                    Text("已用 \(balance.usedFormatted) / 总额 \(balance.totalFormatted) (\(String(format: "%.0f", balance.usagePercentage))%)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
            }
        }
        .sectionPanel()
    }

    private func apiBaseURLSection(_ account: ProviderAccount) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("API Base URL", systemImage: "globe")
                .font(.headline)

            Text("API 服务的根域名，余额查询和模型列表都基于此地址拼接。")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: Spacing.tight) {
                TextField("https://api.deepseek.com", text: $apiBaseURLInput)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: apiBaseURLInput) { _ in }
                if apiBaseURLInput.trimmingCharacters(in: .whitespacesAndNewlines) != initialAPIBaseURL {
                    Image(systemName: "circle.dashed")
                        .foregroundStyle(.orange)
                        .imageScale(.small)
                    Text("未保存")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
            }

            Button("保存") {
                let trimmed = apiBaseURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                accountManager.updateAPIBaseURL(trimmed, for: account.id)
                initialAPIBaseURL = trimmed
            }
            .disabled(apiBaseURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                      || apiBaseURLInput.trimmingCharacters(in: .whitespacesAndNewlines) == initialAPIBaseURL)
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .uniformButtonHeight()
        }
        .sectionPanel()
    }

    private func apiKeySection(_ account: ProviderAccount) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("API Key", systemImage: "key.fill")
                .id("apiKeyAnchor")
                .font(.headline)

            Text("API Key 按账号单独保存，用于本地 Responses 路由代理和余额查询。测试连接成功后会自动保存。")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: Spacing.standard) {
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    if showAPIKey {
                        TextField("sk-...", text: $apiKeyInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.app(.editorBody))
                            .onChange(of: apiKeyInput) { _ in
                                apiKeyStatus.markUnsavedIfPersisted()
                            }
                    } else {
                        SecureField("sk-...", text: $apiKeyInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.app(.editorBody))
                            .onChange(of: apiKeyInput) { _ in
                                apiKeyStatus.markUnsavedIfPersisted()
                            }
                    }
                    apiKeyStatusBadge
                }

                VStack(alignment: .leading, spacing: Spacing.tight) {
                    HStack(spacing: 6) {
                        Button(action: { showAPIKey.toggle() }) {
                            Image(systemName: showAPIKey ? "eye.slash" : "eye")
                                .frame(width: 16, height: 16)
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.regular)
                        .frame(width: 28, height: 28)
                        .disabled(isTesting)
                        .help(showAPIKey ? "隐藏 API Key" : "显示 API Key")

                        if isTesting {
                            ProgressView()
                                .scaleEffect(0.6)
                                .frame(width: 28, height: 28)
                                .help("正在测试连接")
                        }
                    }
                    Color.clear.frame(height: 22)
                }
            }

            HStack(spacing: Spacing.relaxed) {
                Button("保存") {
                    balanceManager.apiKey = apiKeyInput
                    apiKeyStatus = .saved
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .uniformButtonHeight()
                .disabled(apiKeyInput.isEmpty)

                Button("测试连接") {
                    testConnection()
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .uniformButtonHeight()
                .disabled(apiKeyInput.isEmpty || isTesting)

                Button(role: .destructive) {
                    balanceManager.apiKey = nil
                    apiKeyInput = ""
                    apiKeyStatus = .empty
                } label: {
                    Text("清除 API Key")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .tint(.red)
                .uniformButtonHeight()
            }
        }
        .sectionPanel()
    }

    private func testConnection() {
        isTesting = true
        apiKeyStatus = .testing

        let key = apiKeyInput

        Task {
            let result = await balanceManager.validateAPIKey(key)

            await MainActor.run {
                isTesting = false

                switch result {
                case .success:
                    balanceManager.apiKey = key
                    apiKeyStatus = .verified
                case .failure(.invalidAPIKey):
                    apiKeyStatus = .failed("API Key 无效")
                case .failure(.serverError(let code, let message)):
                    if code == 402 {
                        apiKeyStatus = .failed("API Key 可识别，但账户需要验证或充值")
                    } else if code == 429 {
                        apiKeyStatus = .failed("请求过于频繁")
                    } else {
                        apiKeyStatus = .failed("服务器返回错误 (\(code)): \(message)")
                    }
                case .failure(let error):
                    apiKeyStatus = .failed(error.errorDescription ?? "连接失败")
                }
            }
        }
    }

    private func loadFromAccount() {
        renameText = account?.displayName ?? ""
        initialDisplayName = account?.displayName ?? ""
        apiKeyInput = accountManager.resolveAPIKey(for: accountID) ?? ""
        apiKeyStatus = .unsaved
        balanceQueryURLInput = account?.balanceQueryURL ?? ""
        initialBalanceQueryURL = balanceQueryURLInput
        selectedRefreshInterval = account?.refreshInterval ?? 300
        apiBaseURLInput = account?.apiBaseURL ?? ""
        initialAPIBaseURL = apiBaseURLInput
    }

    private func tag(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.caption)
            .padding(.horizontal, Spacing.standard)
            .padding(.vertical, Spacing.tight)
            .background(Capsule().fill(Color.overlayFill))
    }

    private func sectionHeader(_ title: String, systemImage: String, statusColor: Color? = nil) -> some View {
        HStack(spacing: 6) {
            Label(title, systemImage: systemImage)
                .font(.headline)
            Spacer()
            if let color = statusColor {
                statusDot(color: color, size: 8, help: headerDotHelp(for: title))
            }
        }
        .padding(.top, Spacing.tight)
    }

    private func headerDotHelp(for title: String) -> String {
        switch title {
        case "账号": return "账号信息已配置"
        case "连接": return "API Key 已配置"
        case "路由": return routerManager.status.subtitle
        default: return ""
        }
    }

    private func accountHeaderStatusColor(_ account: ProviderAccount) -> Color? {
        return .green
    }

    private func connectionHeaderStatusColor(_ account: ProviderAccount) -> Color? {
        if account.hasAPIKey { return .green }
        return .red
    }

    private func commitRename(input: String, accountID: UUID) -> Bool {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        accountManager.renameAccount(id: accountID, displayName: trimmed)
        return true
    }

    @ViewBuilder
    private var apiKeyStatusBadge: some View {
        let pair: (icon: String, color: Color, text: String)? = {
            switch apiKeyStatus {
            case .empty: return nil
            case .unsaved: return ("circle.dashed", .orange, "未保存")
            case .testing: return nil
            case .verified: return ("checkmark.seal.fill", .green, "已验证")
            case .failed(let msg): return ("xmark.octagon.fill", .red, msg)
            case .saved: return ("checkmark.circle.fill", .blue, "已保存")
            }
        }()
        if let pair {
            StatusBadge(icon: pair.icon, text: pair.text, tint: pair.color)
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.2), value: apiKeyStatus)
        }
    }
}
