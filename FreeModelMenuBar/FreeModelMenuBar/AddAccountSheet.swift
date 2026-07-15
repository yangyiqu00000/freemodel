//
//  AddAccountSheet.swift
//  FreeModelMenuBar
//
//  新增账号弹窗
//

import SwiftUI

struct AddAccountSheet: View {
    let defaultLabel: String
    let onCreate: (_ label: String, _ apiBaseURL: String) -> Void
    let onCancel: () -> Void

    @State private var label: String = ""
    @State private var apiBaseURL: String = ""
    @State private var didInit: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.relaxed) {
            HStack {
                fieldLabel("名称")
                TextField("例如：我的 DeepSeek", text: $label)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                fieldLabel("Base URL")
                TextField("https://api.deepseek.com", text: $apiBaseURL)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: Spacing.tight) {
                Spacer()
                Button("创建") {
                    let trimmedURL = apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalURL = trimmedURL.isEmpty ? "https://freemodel.ai" : trimmedURL
                    onCreate(label, finalURL)
                }
                .disabled(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .font(.caption)
        .padding(Spacing.loose)
        .frame(width: 360)
        .onAppear {
            if !didInit {
                label = defaultLabel
                didInit = true
            }
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .frame(width: 56, alignment: .leading)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
