//
//  AccountManagerTests.swift
//  FreeModelMenuBarTests
//
//  AccountManager CRUD + 迁移逻辑单元测试
//

import XCTest
@testable import FreeModel

// MARK: - Mock Storage

private final class MockAccountStorage: AccountStorage {
    var state: AccountState?

    func loadState() -> AccountState? { state }

    func saveState(_ state: AccountState) {
        self.state = state
    }
}

// MARK: - Tests

@MainActor
final class AccountManagerTests: XCTestCase {

    private func makeManager(autoCreate: Bool = false) -> (AccountManager, MockAccountStorage) {
        let storage = MockAccountStorage()
        let manager = AccountManager(storage: storage, autoCreateDefaultAccount: autoCreate)
        return (manager, storage)
    }

    // MARK: - Init

    func testInit_createsDefaultAccountWhenEmpty() {
        let (manager, _) = makeManager(autoCreate: true)
        XCTAssertEqual(manager.accounts.count, 1)
        XCTAssertEqual(manager.accounts.first?.providerID, "freemodel")
        XCTAssertNotNil(manager.activeAccountID)
    }

    func testInit_doesNotCreateDefaultAccountWhenDisabled() {
        let (manager, _) = makeManager(autoCreate: false)
        XCTAssertTrue(manager.accounts.isEmpty)
        XCTAssertNil(manager.activeAccountID)
    }

    func testInit_loadsFromStorage() {
        let storage = MockAccountStorage()
        let account = ProviderAccount(providerID: "deepseek", displayName: "Test Account")
        storage.state = AccountState(accounts: [account], activeAccountID: account.id)
        let manager = AccountManager(storage: storage, autoCreateDefaultAccount: false)

        XCTAssertEqual(manager.accounts.count, 1)
        XCTAssertEqual(manager.accounts.first?.displayName, "Test Account")
        XCTAssertEqual(manager.accounts.first?.providerID, "deepseek")
        XCTAssertEqual(manager.activeAccountID, account.id)
    }

    // MARK: - Create

    func testCreateAccount_addsToAccounts() {
        let (manager, _) = makeManager(autoCreate: false)
        let account = manager.createAccount(displayName: "My Account", providerID: "deepseek")

        XCTAssertEqual(manager.accounts.count, 1)
        XCTAssertEqual(manager.accounts.first?.displayName, "My Account")
        XCTAssertEqual(manager.accounts.first?.providerID, "deepseek")
        XCTAssertEqual(manager.activeAccountID, account.id)
    }

    func testCreateAccount_autoGeneratesName() {
        let (manager, _) = makeManager(autoCreate: false)
        let account = manager.createAccount(providerID: "deepseek")
        XCTAssertFalse(account.displayName.isEmpty)
        XCTAssertTrue(account.displayName.contains("DeepSeek"))
    }

    func testCreateAccount_incrementsName() {
        let (manager, _) = makeManager(autoCreate: false)
        let first = manager.createAccount(providerID: "deepseek")
        let second = manager.createAccount(providerID: "deepseek")
        XCTAssertNotEqual(first.displayName, second.displayName)
    }

    func testCreateAccount_customAPIBaseURL() {
        let (manager, _) = makeManager(autoCreate: false)
        let account = manager.createAccount(providerID: "custom", apiBaseURL: "https://example.com")
        XCTAssertEqual(account.apiBaseURL, "https://example.com")
    }

    // MARK: - Active account

    func testActiveAccount_nilWhenNoAccounts() {
        let (manager, _) = makeManager(autoCreate: false)
        XCTAssertNil(manager.activeAccount)
    }

    func testActiveAccount_returnsCurrentAccount() {
        let (manager, _) = makeManager(autoCreate: false)
        let account = manager.createAccount(displayName: "Active")
        XCTAssertEqual(manager.activeAccount?.id, account.id)
    }

    // MARK: - Select

    func testSelectAccount_changesActiveAccount() {
        let (manager, _) = makeManager(autoCreate: false)
        let first = manager.createAccount(displayName: "First")
        let second = manager.createAccount(displayName: "Second")
        XCTAssertEqual(manager.activeAccountID, second.id)

        manager.selectAccount(id: first.id)
        XCTAssertEqual(manager.activeAccountID, first.id)
    }

    func testSelectAccount_ignoresUnknownID() {
        let (manager, _) = makeManager(autoCreate: false)
        let account = manager.createAccount(displayName: "Only")
        manager.selectAccount(id: UUID())
        XCTAssertEqual(manager.activeAccountID, account.id)
    }

    // MARK: - Rename

    func testRenameAccount_updatesDisplayName() {
        let (manager, _) = makeManager(autoCreate: false)
        let account = manager.createAccount(displayName: "Old Name")
        manager.renameAccount(id: account.id, displayName: "New Name")
        XCTAssertEqual(manager.account(id: account.id)?.displayName, "New Name")
    }

    func testRenameAccount_ignoresEmptyName() {
        let (manager, _) = makeManager(autoCreate: false)
        let account = manager.createAccount(displayName: "Keep Me")
        manager.renameAccount(id: account.id, displayName: "   ")
        XCTAssertEqual(manager.account(id: account.id)?.displayName, "Keep Me")
    }

    // MARK: - Delete

    func testDeleteAccount_removesFromList() {
        let (manager, _) = makeManager(autoCreate: false)
        let account = manager.createAccount(displayName: "To Delete")
        manager.deleteAccount(id: account.id)
        XCTAssertTrue(manager.accounts.isEmpty)
    }

    func testDeleteAccount_returnsNilForUnknownID() {
        let (manager, _) = makeManager(autoCreate: false)
        _ = manager.createAccount(displayName: "Keep")
        XCTAssertNil(manager.deleteAccount(id: UUID()))
    }

    func testDeleteAccount_switchesActiveIfDeleted() {
        let (manager, _) = makeManager(autoCreate: false)
        let first = manager.createAccount(displayName: "First")
        let second = manager.createAccount(displayName: "Second")
        XCTAssertEqual(manager.activeAccountID, second.id)

        manager.deleteAccount(id: second.id)
        XCTAssertEqual(manager.activeAccountID, first.id)
    }

    // MARK: - Move

    func testMoveAccount_reorders() {
        let (manager, _) = makeManager(autoCreate: false)
        let first = manager.createAccount(displayName: "First")
        let second = manager.createAccount(displayName: "Second")
        let third = manager.createAccount(displayName: "Third")

        // Move first to after third
        manager.moveAccount(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        XCTAssertEqual(manager.accounts.map(\.id), [second.id, third.id, first.id])
    }

    // MARK: - Router settings

    func testUpdateRouterSettings() {
        let (manager, _) = makeManager(autoCreate: false)
        let account = manager.createAccount(displayName: "Router")
        var settings = account.activeRouterSettings
        settings.enabled = true
        settings.port = 45678
        manager.updateRouterSettings(settings, for: account.id)

        let updated = manager.account(id: account.id)?.routerSettings
        XCTAssertEqual(updated?.enabled, true)
        XCTAssertEqual(updated?.port, 45678)
    }

    // MARK: - Persistence

    func testPersist_savesToStorage() {
        let (manager, storage) = makeManager(autoCreate: false)
        let account = manager.createAccount(displayName: "Persisted")
        XCTAssertEqual(storage.state?.accounts.first?.id, account.id)
        XCTAssertEqual(storage.state?.activeAccountID, account.id)
    }
}
