//
//  WelcomeView.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import AppKit
import SwiftUI

struct WelcomeView: View {
    @StateObject private var permissions = PermissionCenter()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var isRelaunching = false
    @State private var relaunchError: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                introduction

                HStack(alignment: .top, spacing: 16) {
                    featureCard(
                        title: "智能识别画面",
                        detail: "识别游戏任务、对话与界面状态，\n让每一步操作都有依据。",
                        caption: "画面感知 · 状态识别",
                        systemName: "eye"
                    )
                    featureCard(
                        title: "自动完成操作",
                        detail: "通过鼠标点击与键盘事件，\n协助完成游戏内的操作。",
                        caption: "自动点按 · 键盘操作",
                        systemName: "hand.point.up.left.fill"
                    )
                }

                permissionSection
                actions
            }
            .frame(maxWidth: 776)
            .padding(.horizontal, 40)
            .padding(.top, 28)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .background(pageBackground)
        .frame(minWidth: 760, minHeight: 600)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { permissions.refresh() }
        }
        .alert("无法重新打开 BetterGI", isPresented: Binding(
            get: { relaunchError != nil },
            set: { if !$0 { relaunchError = nil } }
        )) {
            Button("好", role: .cancel) { relaunchError = nil }
        } message: {
            Text(relaunchError ?? "请退出后手动重新打开应用。")
        }
    }

    private var introduction: some View {
        VStack(spacing: 10) {
            AppIconView()
            Text("欢迎使用 BetterGI")
                .font(.system(size: 32, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text("让操作自动完成，把时间留给探索。")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private func featureCard(
        title: String,
        detail: String,
        caption: String,
        systemName: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: systemName)
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(.blue)
            Text(title)
                .font(.system(size: 19, weight: .semibold))
            Text(detail)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            Text(caption)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.blue)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.primary.opacity(0.07), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }

    private var permissionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("开启必要权限")
                    .font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(permissions.grantedCount) / 2 已开启")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 2)

            ForEach(AppPermission.allCases) { permission in
                permissionRow(permission)
            }

            Text("点击后由 macOS 显示授权提示，也可前往“系统设置 → 隐私与安全性”开启。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if permissions.shouldSuggestRelaunch && !permissions.allGranted {
                Label("在系统设置中开启权限后，请重新打开应用以使权限生效。", systemImage: "info.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func permissionRow(_ permission: AppPermission) -> some View {
        HStack(spacing: 16) {
            Image(systemName: permission.systemImage)
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(permissions.isGranted(permission) ? .green : .blue)
            VStack(alignment: .leading, spacing: 4) {
                Text(permission == .accessibility ? "辅助功能（自动点按）" : permission.title)
                    .font(.system(size: 15, weight: .semibold))
                Text(permission.detail)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)

            if permissions.isGranted(permission) {
                Label("已开启", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.green)
            } else {
                Button(permissions.didRequest(permission) ? "打开系统设置" : "允许访问") {
                    if permissions.didRequest(permission) {
                        permissions.openSystemSettings(for: permission)
                    } else {
                        permissions.request(permission)
                    }
                }
                .buttonStyle(.bordered)
                .tint(.blue)
                .controlSize(.large)
                .accessibilityLabel("\(permission.title)：\(permissions.didRequest(permission) ? "打开系统设置" : "允许访问")")
            }
        }
        .padding(20)
        .frame(minHeight: 56)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 16))
    }

    private var actions: some View {
        HStack {
            Text(permissions.allGranted ? "权限已就绪，可以开始使用" : "完成两项授权后即可继续")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()

            if permissions.shouldSuggestRelaunch && !permissions.allGranted {
                Button(isRelaunching ? "正在重新打开…" : "重新打开 BetterGI", action: relaunch)
                    .disabled(isRelaunching)
            } else {
                Button("开始使用 BetterGI") {
                    permissions.refresh()
                    guard permissions.allGranted else { return }
                    AppPreferences.isAppFirstOpen = false
                    relaunch()
                }
                .disabled(!permissions.allGranted)
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(.blue)
        .controlSize(.large)
    }

    private var pageBackground: Color {
        colorScheme == .dark ? Color(nsColor: .windowBackgroundColor) : Color(red: 245 / 255, green: 247 / 255, blue: 250 / 255)
    }

    private var cardBackground: Color {
        colorScheme == .dark ? Color(nsColor: .controlBackgroundColor) : .white
    }

    private func relaunch() {
        guard !isRelaunching else { return }
        isRelaunching = true
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            Task { @MainActor in
                if let error {
                    isRelaunching = false
                    relaunchError = "\(error.localizedDescription)\n请退出后手动重新打开应用。"
                } else {
                    // 重启本身不代表授权完成，保留首次启动标记。
                    NSApplication.shared.terminateClosingSheets()
                }
            }
        }
    }
}

#Preview {
    WelcomeView()
}
