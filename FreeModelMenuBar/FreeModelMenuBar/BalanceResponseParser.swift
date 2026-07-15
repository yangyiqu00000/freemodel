//
//  BalanceResponseParser.swift
//  FreeModelMenuBar
//
//  将不同服务商的余额 API JSON 响应统一解析为 BalanceInfo。
//  支持格式：OpenRouter auth/key / OpenRouter credits / DeepSeek / OpenAI Subscription / OpenAI Credit Grants / 通用 / 简单。
//  纯函数，无依赖，可直接用于单元测试。
//

import Foundation

struct BalanceResponseParser {
    private init() {}

    static func parseDouble(_ value: Any?) -> Double {
        if let doubleValue = value as? Double {
            return doubleValue
        }
        if let stringValue = value as? String, let doubleValue = Double(stringValue) {
            return doubleValue
        }
        if let intValue = value as? Int {
            return Double(intValue)
        }
        return 0.0
    }

    /// 从 JSON 字典中提取 Double，支持 String/Int/Number 类型。
    /// 仅当 key 存在时返回有效值；不存在或 nil 时返回 nil（区别于 parseDouble 的 0.0 兜底）。
    static func optDouble(_ json: [String: Any], _ key: String) -> Double? {
        guard let raw = json[key] else { return nil }
        // nil inside JSON can be NSNull
        if raw is NSNull { return nil }
        let val = parseDouble(raw)
        // parseDouble returns 0.0 for truly unparseable, but we can't distinguish
        // "key exists with value 0" from "key exists but unparseable". Accept 0.0 as valid.
        return val
    }

    /// 解析余额响应数据
    /// - Parameters:
    ///   - data: API 返回的 JSON 数据
    ///   - endpoint: 请求的端点路径（仅用于日志/调试）
    /// - Returns: 统一后的 BalanceInfo
    static func parseBalanceResponse(_ data: Data, endpoint: String) throws -> BalanceInfo {
        var json = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]

        // OpenRouter /api/v1/auth/key 格式：{ data: { label, usage, limit, limit_remaining, ... } }
        if let dataObj = json["data"] as? [String: Any] {
            json = dataObj
        }

        // OpenRouter /api/v1/auth/key 格式
        if json["limit_remaining"] != nil {
            let limit = parseDouble(json["limit"])
            let usage = parseDouble(json["usage"])
            let remaining = parseDouble(json["limit_remaining"])
            return BalanceInfo(
                totalGranted: limit,
                totalUsed: usage,
                totalRemaining: remaining,
                expiresAt: nil,
                lastUpdated: Date(),
                currency: "USD"
            )
        }

        // OpenRouter /api/v1/credits 格式: { data: { total_credits, total_usage } }
        if let totalCredits = optDouble(json, "total_credits") {
            let totalUsed = optDouble(json, "total_usage") ?? 0
            return BalanceInfo(
                totalGranted: totalCredits,
                totalUsed: totalUsed,
                totalRemaining: totalCredits - totalUsed,
                expiresAt: nil,
                lastUpdated: Date(),
                currency: "USD"
            )
        }

        // DeepSeek 格式: balance_infos
        if let balanceInfos = json["balance_infos"] as? [[String: Any]],
           let firstInfo = balanceInfos.first {
            let currency = firstInfo["currency"] as? String ?? "CNY"
            let totalRemaining = parseDouble(firstInfo["total_balance"])
            let granted = parseDouble(firstInfo["granted_balance"])
            let toppedUp = parseDouble(firstInfo["topped_up_balance"])
            let totalGranted = granted + toppedUp
            let totalUsed = max(0, totalGranted - totalRemaining)

            return BalanceInfo(
                totalGranted: totalGranted > 0 ? totalGranted : totalRemaining,
                totalUsed: totalUsed,
                totalRemaining: totalRemaining,
                expiresAt: nil,
                lastUpdated: Date(),
                currency: currency
            )
        }

        // OpenAI 风格: /v1/dashboard/billing/subscription
        if let hardLimitUSD = optDouble(json, "hard_limit_usd"),
           let accessUntil = optDouble(json, "access_until") {
            let totalUsed = optDouble(json, "total_usage") ?? 0
            return BalanceInfo(
                totalGranted: hardLimitUSD,
                totalUsed: totalUsed / 100.0,
                totalRemaining: hardLimitUSD - (totalUsed / 100.0),
                expiresAt: Date(timeIntervalSince1970: accessUntil),
                lastUpdated: Date()
            )
        }

        // OpenAI 风格: /v1/dashboard/billing/credit_grants
        if let grants = optDouble(json, "total_granted"),
           let used = optDouble(json, "total_used") {
            return BalanceInfo(
                totalGranted: grants,
                totalUsed: used,
                totalRemaining: grants - used,
                expiresAt: nil,
                lastUpdated: Date()
            )
        }

        // 通用格式: balance / remaining / total
        if let balance = optDouble(json, "balance") {
            let total = optDouble(json, "total") ?? optDouble(json, "total_quota") ?? 300.0
            let used = optDouble(json, "used") ?? optDouble(json, "total_used") ?? (total - balance)
            return BalanceInfo(
                totalGranted: total,
                totalUsed: used,
                totalRemaining: balance,
                expiresAt: nil,
                lastUpdated: Date()
            )
        }

        // 简单格式: remaining
        if let remaining = optDouble(json, "remaining") {
            let total = optDouble(json, "total") ?? optDouble(json, "total_quota") ?? 300.0
            return BalanceInfo(
                totalGranted: total,
                totalUsed: total - remaining,
                totalRemaining: remaining,
                expiresAt: nil,
                lastUpdated: Date()
            )
        }

        throw FreeModelError.decodingError
    }
}
