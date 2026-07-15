//
//  ProviderSpecTests.swift
//  FreeModelMenuBarTests
//
//  ProviderSpec 预设 / provider 自动检测单元测试
//

import XCTest
@testable import FreeModel

final class ProviderSpecTests: XCTestCase {

    // MARK: - preset(for:)

    func testPreset_freemodel() {
        let spec = ProviderSpec.preset(for: "freemodel")
        XCTAssertEqual(spec.providerID, "freemodel")
        XCTAssertEqual(spec.displayNamePrefix, "FreeModel")
    }

    func testPreset_deepseek() {
        let spec = ProviderSpec.preset(for: "deepseek")
        XCTAssertEqual(spec.providerID, "deepseek")
        XCTAssertEqual(spec.displayNamePrefix, "DeepSeek")
    }

    func testPreset_openrouter() {
        let spec = ProviderSpec.preset(for: "openrouter")
        XCTAssertEqual(spec.providerID, "openrouter")
        XCTAssertEqual(spec.displayNamePrefix, "OpenRouter")
    }

    func testPreset_modelscope() {
        let spec = ProviderSpec.preset(for: "modelscope")
        XCTAssertEqual(spec.providerID, "modelscope")
        XCTAssertEqual(spec.displayNamePrefix, "ModelScope")
    }

    func testPreset_unknownFallsBackToFreemodel() {
        let spec = ProviderSpec.preset(for: "does-not-exist")
        XCTAssertEqual(spec.providerID, "freemodel")
    }

    func testPreset_caseInsensitive() {
        let spec = ProviderSpec.preset(for: "DeepSeek")
        XCTAssertEqual(spec.providerID, "deepseek")
    }

    // MARK: - detectProvider(from:)

    func testDetectProvider_deepseek() {
        XCTAssertEqual(ProviderSpec.detectProvider(from: "https://api.deepseek.com/v1"), "deepseek")
    }

    func testDetectProvider_openrouter() {
        XCTAssertEqual(ProviderSpec.detectProvider(from: "https://openrouter.ai/api/v1"), "openrouter")
    }

    func testDetectProvider_modelscope() {
        XCTAssertEqual(ProviderSpec.detectProvider(from: "https://api-inference.modelscope.cn/v1"), "modelscope")
    }

    func testDetectProvider_freemodel() {
        XCTAssertEqual(ProviderSpec.detectProvider(from: "https://api.freemodel.dev/v1"), "freemodel")
    }

    func testDetectProvider_unknown_returnsNil() {
        XCTAssertNil(ProviderSpec.detectProvider(from: "https://example.com/v1"))
    }

    func testDetectProvider_caseInsensitive() {
        XCTAssertEqual(ProviderSpec.detectProvider(from: "HTTPS://API.DEEPSEEK.COM"), "deepseek")
    }

    // MARK: - 全体 provider 元数据完整性

    func testAllProviders_haveNonEmptyDefaults() {
        for (_, spec) in ProviderSpec.all {
            XCTAssertFalse(spec.providerID.isEmpty)
            XCTAssertFalse(spec.apiBaseURL.isEmpty)
            XCTAssertFalse(spec.upstreamBaseURL.isEmpty)
            XCTAssertFalse(spec.defaultModel.isEmpty)
            XCTAssertFalse(spec.routeModel.isEmpty)
            XCTAssertFalse(spec.displayNamePrefix.isEmpty)
        }
    }

    func testAllProviders_haveValidUpstreamURLs() {
        for (_, spec) in ProviderSpec.all {
            XCTAssertNotNil(URL(string: spec.upstreamBaseURL))
            XCTAssertTrue(spec.upstreamBaseURL.hasPrefix("https://"))
        }
    }
}
