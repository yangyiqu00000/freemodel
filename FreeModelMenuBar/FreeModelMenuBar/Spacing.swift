//
//  Spacing.swift
//  FreeModelMenuBar
//
//  全局 spacing 尺度（5 档语义 token）
//

import Foundation

/// 全局 spacing 尺度（5 档语义 token）
/// - tight (4): 紧凑排版（如 HStack 内 icon + text 紧贴）
/// - standard (8): 标准间距（最常用，VStack/HStack 段内）
/// - relaxed (12): 段间呼吸（详情区子段）
/// - loose (16): 大段间隔（详情区 section 之间）
/// - section (24): 详情区外圈 padding
/// 其余 2/6/10/14/18/20 为单点特殊用途，保留原值
enum Spacing {
    static let tight: CGFloat = 4
    static let standard: CGFloat = 8
    static let relaxed: CGFloat = 12
    static let loose: CGFloat = 16
    static let section: CGFloat = 24
}
