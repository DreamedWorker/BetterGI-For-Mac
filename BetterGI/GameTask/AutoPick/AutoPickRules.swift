//
//  AutoPickRules.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import Foundation

/// 上游默认名单为精确匹配；额外排除容易误触的动态交互。
nonisolated struct AutoPickRules {
    let mode: AutoPickMode
    let items: Set<String>
    var customInclude: Set<String> = []
    var customExclude: Set<String> = []
    var fuzzyExclude: [String] = []
    
    func allows(_ raw: String) -> Bool {
        let text = Self.normalize(raw)
        guard !text.isEmpty, text.count > 1 || text == "盐" || text == "糖" else { return false }
        guard !text.contains("长时间"), !text.contains("聚所"), !text.contains("月谕圣牌"),
              !(text.contains("我在") && ["声望", "回声", "悬木人", "流泉"].contains(where: text.contains)),
              !(text.contains("霜月") && text.contains("坊")),
              !text.contains("叮铃"), !text.contains("眶螂"),
              !(text.contains("蛋卷") && text.contains("坊")),
              !["西风成垒", "望崖营壁", "魔女的花园"].contains(where: text.contains) else { return false }
        if mode == .whitelist {
            return !customExclude.contains(text) && (items.contains(text) || customInclude.contains(text))
        }
        if customInclude.contains(text) { return true }
        return !items.contains(text) && !customExclude.contains(text) && !fuzzyExclude.contains(where: text.contains)
    }
    
    /// 每行一条，去除两端空白并去重；保留条目内部空格。
    static func parseList(_ text: String) -> Set<String> {
        Set(text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
    }

    static func parseKeywords(_ text: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",，、;；").union(.whitespacesAndNewlines)
        var seen = Set<String>()
        return text.components(separatedBy: separators).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    static func normalize(_ text: String) -> String {
        let normalized = text.filter { !$0.isWhitespace }.map { c -> Character in
            switch c { case "【", "[": return "「"; case "】", "]": return "」"; default: return c }
        }
        func isChinese(_ c: Character) -> Bool {
            c.unicodeScalars.count == 1 && c.unicodeScalars.allSatisfy { (0x4E00...0x9FFF).contains($0.value) }
        }
        var characters = Array(normalized.drop { $0 != "「" && !isChinese($0) })
        while let last = characters.last, last != "」", last != "！", !isChinese(last) { characters.removeLast() }
        if characters.contains("「") && !characters.contains("」") { characters.append("」") }
        else if characters.contains("」") && !characters.contains("「") { characters.insert("「", at: 0) }
        return String(characters)
    }
}
