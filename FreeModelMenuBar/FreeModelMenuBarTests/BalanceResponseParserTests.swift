//
//  BalanceResponseParserTests.swift
//  FreeModelMenuBarTests
//
//  BalanceResponseParser 单元测试
//

import XCTest
@testable import FreeModel

final class BalanceResponseParserTests: XCTestCase {

    // MARK: - parseDouble

    func testParseDouble_fromDouble() {
        XCTAssertEqual(BalanceResponseParser.parseDouble(3.14), 3.14, accuracy: 0.001)
    }

    func testParseDouble_fromString() {
        XCTAssertEqual(BalanceResponseParser.parseDouble("42.5"), 42.5, accuracy: 0.001)
    }

    func testParseDouble_fromInt() {
        XCTAssertEqual(BalanceResponseParser.parseDouble(10), 10.0, accuracy: 0.001)
    }

    func testParseDouble_fromNil() {
        XCTAssertEqual(BalanceResponseParser.parseDouble(nil), 0.0, accuracy: 0.001)
    }

    func testParseDouble_fromInvalidString() {
        XCTAssertEqual(BalanceResponseParser.parseDouble("not_a_number"), 0.0, accuracy: 0.001)
    }

    // MARK: - optDouble

    func testOptDouble_keyExists() {
        let json: [String: Any] = ["balance": 100.0]
        XCTAssertEqual(BalanceResponseParser.optDouble(json, "balance"), 100.0)
    }

    func testOptDouble_keyMissing() {
        let json: [String: Any] = [:]
        XCTAssertNil(BalanceResponseParser.optDouble(json, "balance"))
    }

    func testOptDouble_nullValue() {
        let json: [String: Any] = ["balance": NSNull()]
        XCTAssertNil(BalanceResponseParser.optDouble(json, "balance"))
    }

    // MARK: - parseBalanceResponse: 各服务商格式

    private func parse(_ jsonString: String, endpoint: String = "/balance") throws -> BalanceInfo {
        let data = Data(jsonString.utf8)
        return try BalanceResponseParser.parseBalanceResponse(data, endpoint: endpoint)
    }

    func testParseOpenRouterAuthKey() throws {
        let json = """
        {"data":{"label":"My Key","usage":12.34,"limit":100.00,"limit_remaining":87.66,"is_free_tier":false}}
        """
        let r = try parse(json, endpoint: "/api/v1/auth/key")
        XCTAssertEqual(r.totalGranted, 100.00, accuracy: 0.001)
        XCTAssertEqual(r.totalUsed, 12.34, accuracy: 0.001)
        XCTAssertEqual(r.totalRemaining, 87.66, accuracy: 0.001)
        XCTAssertEqual(r.currency, "USD")
        XCTAssertEqual(r.currencySymbol, "$")
    }

    func testParseOpenRouterCredits() throws {
        let json = """
        {"data":{"total_credits":50.00,"total_usage":20.00}}
        """
        let r = try parse(json, endpoint: "/api/v1/credits")
        XCTAssertEqual(r.totalGranted, 50.00, accuracy: 0.001)
        XCTAssertEqual(r.totalUsed, 20.00, accuracy: 0.001)
        XCTAssertEqual(r.totalRemaining, 30.00, accuracy: 0.001)
        XCTAssertEqual(r.currency, "USD")
    }

    func testParseDeepSeek() throws {
        let json = """
        {"balance_infos":[{"currency":"CNY","total_balance":88.50,"granted_balance":50.00,"topped_up_balance":50.00}]}
        """
        let r = try parse(json, endpoint: "/user/balance")
        XCTAssertEqual(r.totalGranted, 100.00, accuracy: 0.001)
        XCTAssertEqual(r.totalRemaining, 88.50, accuracy: 0.001)
        XCTAssertEqual(r.totalUsed, 11.50, accuracy: 0.001)
        XCTAssertEqual(r.currency, "CNY")
        XCTAssertEqual(r.currencySymbol, "￥")
    }

    func testParseOpenAISubscription() throws {
        let json = """
        {"hard_limit_usd":120.00,"access_until":1893456000,"total_usage":4567}
        """
        let r = try parse(json, endpoint: "/v1/dashboard/billing/subscription")
        XCTAssertEqual(r.totalGranted, 120.00, accuracy: 0.001)
        XCTAssertEqual(r.totalUsed, 45.67, accuracy: 0.001)
        XCTAssertEqual(r.totalRemaining, 74.33, accuracy: 0.001)
        XCTAssertEqual(r.expiresAt, Date(timeIntervalSince1970: 1_893_456_000))
    }

    func testParseOpenAICreditGrants() throws {
        let json = """
        {"total_granted":50.00,"total_used":12.50,"total_available":37.50}
        """
        let r = try parse(json, endpoint: "/v1/dashboard/billing/credit_grants")
        XCTAssertEqual(r.totalGranted, 50.00, accuracy: 0.001)
        XCTAssertEqual(r.totalUsed, 12.50, accuracy: 0.001)
        XCTAssertEqual(r.totalRemaining, 37.50, accuracy: 0.001)
    }

    func testParseGeneric() throws {
        let json = """
        {"balance":25.00,"total":100.00,"used":75.00}
        """
        let r = try parse(json, endpoint: "/balance")
        XCTAssertEqual(r.totalGranted, 100.00, accuracy: 0.001)
        XCTAssertEqual(r.totalUsed, 75.00, accuracy: 0.001)
        XCTAssertEqual(r.totalRemaining, 25.00, accuracy: 0.001)
    }

    func testParseSimple() throws {
        let json = """
        {"remaining":30.00,"total":200.00}
        """
        let r = try parse(json, endpoint: "/remaining")
        XCTAssertEqual(r.totalGranted, 200.00, accuracy: 0.001)
        XCTAssertEqual(r.totalUsed, 170.00, accuracy: 0.001)
        XCTAssertEqual(r.totalRemaining, 30.00, accuracy: 0.001)
    }

    func testParseUnknownFormatThrows() throws {
        let data = Data(#"{"foo":"bar"}"#.utf8)

        XCTAssertThrowsError(try BalanceResponseParser.parseBalanceResponse(data, endpoint: "/unknown")) { error in
            guard let freeModelErr = error as? FreeModelError else {
                XCTFail("Expected FreeModelError, got \(type(of: error))")
                return
            }
            XCTAssertEqual(freeModelErr, .decodingError)
        }
    }
}
