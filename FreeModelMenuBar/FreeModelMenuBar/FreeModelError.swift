//
//  FreeModelError.swift
//  FreeModelMenuBar
//
//  API 错误类型
//

import Foundation

/// API 错误类型
enum FreeModelError: LocalizedError, Equatable {
    case invalidAPIKey
    case networkError(Error)
    case invalidResponse
    case serverError(Int, String)
    case decodingError

    static func == (lhs: FreeModelError, rhs: FreeModelError) -> Bool {
        switch (lhs, rhs) {
        case (.invalidAPIKey, .invalidAPIKey),
             (.invalidResponse, .invalidResponse),
             (.decodingError, .decodingError):
            return true
        case (.serverError(let lCode, let lMsg), .serverError(let rCode, let rMsg)):
            return lCode == rCode && lMsg == rMsg
        case (.networkError, .networkError):
            // Error 本身不可比较，仅在「同为网络错误」时视为相等
            return true
        default:
            return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidAPIKey:
            return "API Key 无效，请在设置中检查"
        case .networkError(let error):
            return "网络错误: \(error.localizedDescription)"
        case .invalidResponse:
            return "服务器返回了无效的响应"
        case .serverError(let code, let message):
            return "服务器错误 (\(code)): \(message)"
        case .decodingError:
            return "数据解析失败"
        }
    }
}
