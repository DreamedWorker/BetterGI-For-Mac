//
//  ContentView.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import SwiftUI

struct ContentView: View {
    @State private var selectedFeature: AppFeature = .main
    @Environment(LogViewModel.self) private var logger
    
    @ViewBuilder
    var body: some View {
        if !AppPreferences.isAppFirstOpen {
            NavigationSplitView(
                sidebar: {
                    List(selection: $selectedFeature) {
                        ForEach(AppFeature.allCases) { feature in
                            Label(feature.title, systemImage: feature.systemImage)
                                .tag(feature)
                        }
                    }
                    .navigationSplitViewColumnWidth(min: 180, ideal: 230, max: 250)
                },
                detail: {}
            )
        } else {
            WelcomeView()
        }
    }
}

private enum AppFeature: String, CaseIterable, Identifiable {
    case main
    case realtimeTasks

    var id: String { rawValue }

    var title: String {
        switch self {
        case .main:
            return "启动"
        case .realtimeTasks:
            return "实时任务"
        }
    }

    var systemImage: String {
        switch self {
        case .main:
            return "play"
        case .realtimeTasks:
            return "bolt"
        }
    }
}

#Preview {
    ContentView()
}
