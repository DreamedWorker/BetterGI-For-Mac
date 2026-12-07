//
//  GameRunMode.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import Foundation

enum GameRunMode: String, CaseIterable, Identifiable {
    case wine, cloud
    var id: String { rawValue }
    var title: String { self == .wine ? "兼容模式" : "云原神" }
    var subtitle: String { self == .wine ? "通过 Wine 运行，连接已有游戏窗口" : "通过内置网页运行，无需安装游戏" }
    var symbol: String { self == .wine ? "desktopcomputer" : "cloud" }
}
