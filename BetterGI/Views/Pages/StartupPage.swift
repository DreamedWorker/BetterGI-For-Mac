//
//  StartupPage.swift
//  BetterGI
//
//  Created by 鸳汐 on 2026/11/25.
//

import SwiftUI
import ScreenCaptureKit

struct StartupPage: View {
    @Bindable var shared: StartupViewModel
    @Bindable var logger: LogViewModel
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("准备好，开始探索")
                        .font(.system(size: 28, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("选择原神的运行方式，连接你的游戏画面。")
                        .foregroundStyle(.secondary)
                }
                
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("运行方式")
                    HStack(spacing: 12) {
                        ForEach(GameRunMode.allCases) { item in
                            Button {
                                shared.mode = item
                            } label: {
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack {
                                        Image(systemName: item.symbol).font(.title2)
                                        Spacer()
                                        Image(systemName: shared.mode == item ? "checkmark.circle.fill" : "circle")
                                    }
                                    Text(item.title).font(.headline)
                                    Text(item.subtitle).font(.callout).foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(20)
                                .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                                .background(shared.mode == item ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
                                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(shared.mode == item ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: shared.mode == item ? 2 : 1))
                                .contentShape(RoundedRectangle(cornerRadius: 16))
                            }
                            .disabled(shared.isBusy)
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(shared.mode == item ? .isSelected : [])
                        }
                    }
                }
                
                GroupBox {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            Label(shared.mode == .wine ? "连接游戏窗口" : "打开云原神", systemImage: shared.mode.symbol)
                                .font(.headline)
                            Spacer()
                            Text(shared.mode == .wine ? (shared.selectedWindow == nil ? "未选择" : "已选择") : "独立游戏窗口")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if shared.mode == .wine { wineControls } else { cloudControls }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                
                HStack {
                    Spacer()
                    if shared.isRunning {
                        Button("停止运行") { Task { await shared.stopGate() } }
                            .disabled(shared.isBusy)
                    } else {
                        Button("启动运行") { Task { await shared.startGate() } }
                            .buttonStyle(.borderedProminent)
                            .disabled(shared.isBusy)
                    }
                }
                .padding(16)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
                
                StartupLogView(logs: logger.logs, onClear: logger.clearLogs)
                    .frame(height: 260)
            }
            .frame(maxWidth: 760)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle("启动")
        .frame(minWidth: 530)
    }
    
    private var wineControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("先通过 Wine 启动 Windows 版原神，再选择对应窗口。")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Picker("游戏窗口", selection: $shared.selectedWindowID) {
                    Text("选择原神窗口").tag(nil as CGWindowID?)
                    ForEach(shared.avaliableWindows, id: \.windowID) { window in
                        Text("\(window.owningApplication?.applicationName ?? "应用") · \(window.title ?? "未命名窗口")")
                            .tag(Optional(window.windowID))
                    }
                }
                Button { Task { await shared.getOrRefreshAvailableContents() } } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }.disabled(shared.isRefreshing)
            }
            
            if shared.isRefreshing { ProgressView().controlSize(.small) }
            if let windowError = shared.windowError {
                Label(windowError, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            } else if shared.avaliableWindows.isEmpty && !shared.isRefreshing {
                Text("暂无可用窗口，请确认游戏已经启动且未最小化。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            
            Text("自动操作时需保持游戏位于前台，建议使用 16:9 游戏画面。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    
    private var cloudControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("在 BetterGI 的独立游戏窗口中登录并进入云原神。")
                .font(.callout).foregroundStyle(.secondary)
            Button("打开云原神窗口", systemImage: "arrow.up.forward.app", action: shared.openCloudGame)
                .buttonStyle(.borderedProminent).controlSize(.large)
            Text("进入游戏后，返回这里启动取帧。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    
    private func sectionTitle(_ title: String) -> some View {
        Text(title).font(.headline).accessibilityAddTraits(.isHeader)
    }
}
