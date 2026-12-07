//
//  AutoPickSettingsPanel.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import SwiftUI

struct AutoPickSettingsPanel: View {
    @Bindable var shared: StartupViewModel
    @AppStorage("autoPick.enabled") private var isEnabled = false
    @AppStorage("autoPick.matchThreshold") private var matchThreshold = 0.75
    @AppStorage("autoPick.recognizesItemName") private var recognizesItemName = true
    @AppStorage("autoPick.keywordFilterEnabled") private var keywordFilterEnabled = false
    @AppStorage("autoPick.keywords") private var keywords = ""
    @State private var showingItems = false
    @State private var showingRules = false
    @AppStorage("autoPick.mode") private var mode: AutoPickMode = .whitelist
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("拾取")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            
            GroupBox {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 14) {
                        Image(systemName: "hand.raised.fingers.spread.fill")
                            .font(.title3)
                            .foregroundStyle(.tint)
                            .frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("自动拾取").font(.headline)
                            Text("识别附近可拾取的物品，并自动按下交互键。")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 12)
                        Toggle("自动拾取", isOn: $isEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .disabled(shared.isRunning || shared.isBusy)
                    }
                    Divider()
                    Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 14) {
                        GridRow {
                            Text("拾取模式").foregroundStyle(.secondary)
                            HStack {
                                Picker("拾取模式", selection: $mode) {
                                    ForEach(AutoPickMode.allCases, id: \.self) { item in
                                        Text(item.title).tag(item)
                                    }
                                }
                                .labelsHidden()
                                .fixedSize()
                                .disabled(shared.isRunning || shared.isBusy)
                                Spacer()
                                Button("配置自定义名单") { showingRules = true }
                                    .disabled(shared.isRunning || shared.isBusy)
                                Button("查看默认名单") { showingItems = true }
                            }
                        }
                        GridRow {
                            Text("交互按键").foregroundStyle(.secondary)
                            Text("F")
                        }
                        GridRow {
                            Text("文字识别").foregroundStyle(.secondary)
                            Text("Apple Vision · 简体中文")
                        }
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("拾取键匹配度")
                            Spacer()
                            Text(matchThreshold, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                        Slider(value: $matchThreshold, in: 0.6...0.95, step: 0.01)
                            .accessibilityLabel("拾取键最低匹配度")
                        Text("匹配度越高，识别条件越严格。")
                            .font(.caption).foregroundStyle(.secondary)
                        Toggle("识别物品名称", isOn: $recognizesItemName)
                        if recognizesItemName {
                            Toggle("按关键词筛选", isOn: $keywordFilterEnabled)
                            if keywordFilterEnabled {
                                TextField("输入关键词，以逗号或空格分隔", text: $keywords)
                                    .textFieldStyle(.roundedBorder)
                                Text("名称包含任一关键词且符合拾取模式时才会拾取；留空时不拾取。")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        } else {
                            Label("关闭名称识别后，黑白名单与关键词筛选均不生效。", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                    .disabled(shared.isRunning || shared.isBusy)
                    Text(shared.isRunning ? "停止运行后可更改自动拾取设置。" : "\(recognizesItemName ? mode.description : "不识别物品名称。")启动运行后，保持游戏窗口位于前台。")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { shared.automation.autoPickEnabled = isEnabled }
        .onChange(of: isEnabled) { _, value in shared.automation.autoPickEnabled = value }
        .sheet(isPresented: $showingItems) { AutoPickDefaultItemsSheet(mode: mode) }
        .sheet(isPresented: $showingRules) { AutoPickCustomRulesSheet(mode: mode) }
    }
}

private struct AutoPickCustomRulesSheet: View {
    let mode: AutoPickMode
    @Environment(\.dismiss) private var dismiss
    @AppStorage("autoPick.whitelist.include") private var whiteInclude = ""
    @AppStorage("autoPick.whitelist.exclude") private var whiteExclude = ""
    @AppStorage("autoPick.blacklist.include") private var blackInclude = ""
    @AppStorage("autoPick.blacklist.exclude") private var blackExclude = ""
    @AppStorage("autoPick.blacklist.fuzzy") private var blackFuzzy = ""
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("自定义\(mode.title)规则").font(.title2.weight(.semibold))
                    Text("每行输入一项，修改会自动保存，下次启动运行时生效。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            if mode == .whitelist {
                editor("额外拾取", description: "与默认拾取名单合并。", text: $whiteInclude)
                editor("不拾取", description: "优先排除默认和自定义拾取名单中的项目。", text: $whiteExclude)
            } else {
                editor("不拾取", description: "与默认不拾取名单合并，精确匹配。", text: $blackExclude)
                editor("模糊不拾取", description: "名称包含任一条目时不拾取。", text: $blackFuzzy)
                editor("优先拾取", description: "优先于不拾取名单；对话和设置图标仍会跳过。", text: $blackInclude)
            }
        }
        .padding(24)
        .frame(minWidth: 500, minHeight: 500)
    }
    
    private func editor(_ title: String, description: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.headline)
            Text(description).font(.caption).foregroundStyle(.secondary)
            TextEditor(text: text)
                .font(.body)
                .frame(minHeight: 65, maxHeight: .infinity)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                .accessibilityLabel(title)
        }
    }
}

private struct AutoPickDefaultItemsSheet: View {
    let mode: AutoPickMode
    @Environment(\.dismiss) private var dismiss
    @State private var items: [String] = []
    @State private var search = ""
    @State private var error: String?
    
    private var filtered: [String] {
        search.isEmpty ? items : items.filter { $0.localizedStandardContains(search) }
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(mode == .whitelist ? "默认拾取名单" : "默认不拾取名单").font(.title2.weight(.semibold))
                    Text(mode == .whitelist ? "自动拾取会识别并拾取名单中的物品。" : "自动拾取会跳过名单中的交互项。")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            TextField("搜索物品", text: $search)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("搜索物品")
            if let error {
                ContentUnavailableView("无法读取名单", systemImage: "exclamationmark.triangle", description: Text(error))
            } else if filtered.isEmpty {
                ContentUnavailableView.search(text: search)
            } else {
                List(filtered, id: \.self) { Text($0) }
                    .overlay(alignment: .bottomTrailing) {
                        Text("\(filtered.count) 项")
                            .font(.caption).foregroundStyle(.secondary)
                            .padding(8)
                    }
            }
        }
        .padding(24)
        .frame(minWidth: 440, minHeight: 480)
        .task {
            do {
                guard let root = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
                let url = root.appendingPathComponent("Resource/GameTasks/AutoPick/" + mode.fileName)
                items = Array(Set(try JSONDecoder().decode([String].self, from: Data(contentsOf: url)))).sorted()
            } catch { self.error = error.localizedDescription }
        }
    }
}
