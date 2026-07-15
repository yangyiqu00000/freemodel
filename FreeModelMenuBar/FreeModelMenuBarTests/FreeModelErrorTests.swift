//
//  FreeModelErrorTests.swift
//  FreeModelMenuBarTests
//
//  FreeModelError 描述文案单元测试
//

import XCTest
@testable import FreeModel

final class FreeModelErrorTests: XCTestCase {

    func testErrorDescription_invalidAPIKey() {
        XCTAssertEqual(FreeModelError.invalidAPIKey.errorDescription, "API Key 无效，请在设置中检查")
    }

    func testErrorDescription_networkError() {
        let underlying = NSError(domain: "test", code: -1, userInfo: [NSLocalizedDescriptionKey: "boom"])
        let desc = FreeModelError.networkError(underlying).errorDescription
        XCTAssertNotNil(desc)
        XCTAssertTrue(desc?.contains("网络错误") ?? false)
    }

    func testErrorDescription_invalidResponse() {
        XCTAssertEqual(FreeModelError.invalidResponse.errorDescription, "服务器返回了无效的响应")
    }

    func testErrorDescription_serverError() {
        let desc = FreeModelError.serverError(500, "internal").errorDescription
        XCTAssertNotNil(desc)
        XCTAssertTrue(desc?.contains("500") ?? false)
        XCTAssertTrue(desc?.contains("internal") ?? false)
    }

    func testErrorDescription_decodingError() {
        XCTAssertEqual(FreeModelError.decodingError.errorDescription, "数据解析失败")
    }

    func testAllCases_haveNonNilDescription() {
        let cases: [FreeModelError] = [
            .invalidAPIKey,
            .networkError(NSError(domain: "t", code: 0)),
            .invalidResponse,
            .serverError(400, "bad"),
            .decodingError
        ]
        for c in cases {
            XCTAssertNotNil(c.errorDescription)
            XCTAssertFalse(c.errorDescription?.isEmpty ?? true)
        }
    }
}
