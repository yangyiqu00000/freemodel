//
//  AddCodexConfigSheet.swift
//  FreeModelMenuBar
//
//  新增 Codex 注入配置弹窗
//

import SwiftUI

struct AddCodexConfigSheet: View {
    let defaultLabel: String
    let defaultProviderID: String
    let onPickOfficial: (_ label: String) -> Void
    let onPickThirdParty: (_ label: String, _ providerID: String) -> Void
    let onCancel: () -> Void

    @State private var label: String = ""
    @State private var providerID: String = ""
    @State private var didInit: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.relaxed) {
            HStack {
                fieldLabel("标签")
                TextField("例如：本地 relay", text: $label)
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                fieldLabel("Provider")
                TextField("例如：local-relay", text: $providerID)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text("种类")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: [
                    GridItem(.flexible(), spacing: 6),
                    GridItem(.flexible(), spacing: 6)
                ], spacing: 6) {
                    Button {
                        onPickOfficial(label)
                    } label: {
                        Label("官方", systemImage: "person.crop.circle.badge.checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    Button {
                        onPickThirdParty(label, providerID)
                    } label: {
                        Label("第三方", systemImage: "square.and.pencil")
                            .frame(maxWidth: .infinity)
                    }
                }
            }

            HStack {
                Spacer()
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
                providerID = defaultProviderID
                didInit = true
            }
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .frame(width: 64, alignment: .leading)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
