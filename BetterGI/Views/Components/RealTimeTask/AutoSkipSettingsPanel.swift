//
//  AutoSkipSettingsPanel.swift
//  BetterGI
//
//  Created by 鸳汐 on 2026/11/26.
//

import SwiftUI

struct AutoSkipSettingsPanel: View {
    @Bindable var shared: StartupViewModel
    @AppStorage("autoSkip.enabled") private var isEnabled = false
    @AppStorage("autoSkip.quickSkip") private var quickSkip = true
    @AppStorage("autoSkip.selectOptions") private var selectOptions = true
    @AppStorage("autoSkip.closePopups") private var closePopups = true
    @AppStorage("autoSkip.claimDailyRewards") private var claimDailyRewards = true
    @AppStorage("autoSkip.redispatchExpeditions") private var redispatchExpeditions = true
    @AppStorage("autoSkip.interactWithKatheryne") private var interactWithKatheryne = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("剧情")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            GroupBox {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: "text.bubble.fill")
                            .font(.title3)
                            .foregroundStyle(.tint)
                            .frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("自动剧情").font(.headline)
                            Text("识别剧情画面，自动推进对话并处理选项和弹出页。")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        Toggle("自动剧情", isOn: $isEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .disabled(shared.isRunning || shared.isBusy)
                    }
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("快速跳过对话", isOn: $quickSkip)
                        Text("剧情自动播放时按空格推进对话；关闭后可正常收听语音。")
                            .font(.caption).foregroundStyle(.secondary)
                        Toggle("自动选择对话选项", isOn: $selectOptions)
                        Text("优先处理凯瑟琳的奖励选项，普通对话通过键盘选择最后一个选项。")
                            .font(.caption).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle("自动领取每日委托奖励", isOn: $claimDailyRewards)
                            Toggle("自动重新派遣", isOn: $redispatchExpeditions)
                            Toggle("靠近时自动与凯瑟琳交谈", isOn: $interactWithKatheryne)
                                .disabled(!claimDailyRewards && !redispatchExpeditions)
                        }
                        .disabled(!selectOptions)
                        Toggle("关闭剧情弹窗", isOn: $closePopups)
                        Text("在剧情期间识别并关闭弹出页、道具和角色弹窗。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .disabled(!isEnabled || shared.isRunning || shared.isBusy)
                    Text(shared.isRunning ? "停止运行后可更改自动剧情设置。" : "启动运行后，请保持游戏窗口位于前台，并在游戏中启用对话自动播放。")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { shared.automation.autoSkipEnabled = isEnabled }
        .onChange(of: isEnabled) { _, value in shared.automation.autoSkipEnabled = value }
    }
}
