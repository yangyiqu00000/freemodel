//
//  BalanceInfo.swift
//  FreeModelMenuBar
//
//  余额信息模型
//

import Foundation

/// 余额信息模型
struct BalanceInfo: Codable, Equatable {
    let totalGranted: Double
    let totalUsed: Double
    let totalRemaining: Double
    let expiresAt: Date?
    let lastUpdated: Date
    let currency: String?

    init(
        totalGranted: Double,
        totalUsed: Double,
        totalRemaining: Double,
        expiresAt: Date?,
        lastUpdated: Date,
        currency: String? = nil
    ) {
        self.totalGranted = totalGranted
        self.totalUsed = totalUsed
        self.totalRemaining = totalRemaining
        self.expiresAt = expiresAt
        self.lastUpdated = lastUpdated
        self.currency = currency
    }

    var currencySymbol: String {
        (currency == "CNY" || currency == "人民币") ? "￥" : "$"
    }

    /// 统一 3 个 *Formatted 字段，避免各处重复 String(format:)
    private func formatAmount(_ value: Double) -> String {
        String(format: "%@%.2f", currencySymbol, value)
    }

    var remainingFormatted: String { formatAmount(totalRemaining) }
    var usedFormatted: String { formatAmount(totalUsed) }
    var totalFormatted: String { formatAmount(totalGranted) }

    var usagePercentage: Double {
        guard totalGranted > 0 else { return 0 }
        return (totalUsed / totalGranted) * 100
    }

    var isLow: Bool {
        totalRemaining < 5.0
    }

    var isExhausted: Bool {
        totalRemaining <= 0
    }
}
