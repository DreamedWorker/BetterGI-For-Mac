//
//  RealtimeTaskPage.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import SwiftUI

struct RealtimeTaskPage: View {
    @Bindable var shared: StartupViewModel
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("实时任务")
                        .font(.system(size: 28, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("在游戏运行时自动执行你启用的任务。")
                        .foregroundStyle(.secondary)
                }
                AutoPickSettingsPanel(shared: shared)
                AutoSkipSettingsPanel(shared: shared)
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle("实时任务")
        .frame(minWidth: 530)
    }
}
