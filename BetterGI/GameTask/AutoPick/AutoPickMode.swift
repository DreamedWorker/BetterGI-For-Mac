//
//  AutoPickMode.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import Foundation

nonisolated enum AutoPickMode: String, CaseIterable {
    case whitelist, blacklist
    
    var title: String { self == .whitelist ? "白名单" : "黑名单" }
    var fileName: String { self == .whitelist ? "default_pick_white_lists.json" : "default_pick_black_lists.json" }
    var description: String {
        self == .whitelist ? "仅拾取名单中的物品。" : "拾取不在名单中的交互项。"
    }
}
