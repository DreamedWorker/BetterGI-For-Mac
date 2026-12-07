//
//  AutoPickTrigger.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreGraphics
import Foundation

/// 资源按画面尺寸解析；调用方应在尺寸变化时重新准备。
nonisolated struct AutoPickAssets {
    let pick: RecognitionConfiguration.ResolvedObject
    let excludedKey: RecognitionConfiguration.ResolvedObject
    let settings: RecognitionConfiguration.ResolvedObject
    let chat: RecognitionConfiguration.ResolvedObject
    
    init(resourceDirectory: URL, viewport: CGSize) throws {
        let pickDirectory = resourceDirectory.appendingPathComponent("GameTasks/AutoPick", isDirectory: true)
        let pickConfig = try RecognitionConfiguration.load(from: pickDirectory.appendingPathComponent("Recognition.json"))
        pick = try pickConfig.resolve("F", viewport: viewport, taskDirectory: pickDirectory)
        excludedKey = try pickConfig.resolve("L", viewport: viewport, taskDirectory: pickDirectory)
        settings = try pickConfig.resolve("SettingsIcon", viewport: viewport, taskDirectory: pickDirectory)
        let skipDirectory = resourceDirectory.appendingPathComponent("GameTasks/AutoSkip", isDirectory: true)
        let skipConfig = try RecognitionConfiguration.load(from: skipDirectory.appendingPathComponent("Recognition.json"))
        chat = try skipConfig.resolve("ChatIcon", viewport: viewport, taskDirectory: skipDirectory)
    }
}

/// 不负责 UI 和调度注册。名单及识别服务由调用方提供。
nonisolated final class AutoPickTrigger: GameTaskTrigger {
    let name = "自动拾取"
    let priority = 30
    var isEnabled: Bool { enabled() }
    private let enabled: () -> Bool
    var isSuppressed: () -> Bool = { false }
    private let keyboard: KeyboardInput
    private let textRecognizer: TextRecognizer
    private let templateMatcher = TemplateMatcher()
    private let resourceDirectory: URL
    private let rules: AutoPickRules
    private let matchThreshold: Double
    private let recognizesItemName: Bool
    private let keywordFilterEnabled: Bool
    private let keywords: [String]
    private let iconOffset: CGFloat
    private let textLeft: CGFloat
    private let textRight: CGFloat
    private static let scaleFactors: [CGFloat] = [1, 0.94, 1.06]
    private var lastSkip: (item: String, rule: String)?

    private var lastPressTime: TimeInterval = -.infinity
    private var cachedSize: CGSize?
    private var assets: AutoPickAssets?
    private let onPick: (String?) -> Void
    private let onSkip: (String, String) -> Void
    private let onError: (Error) -> Void
    
    init(resourceDirectory: URL, keyboard: KeyboardInput, enabled: @escaping () -> Bool,
         rules: AutoPickRules, matchThreshold: Double, recognizesItemName: Bool, keywordFilterEnabled: Bool, keywords: [String], iconOffset: CGFloat, textLeft: CGFloat, textRight: CGFloat,
         textRecognizer: TextRecognizer = TextRecognizer(languages: ["zh-Hans", "en-US"]),
         onPick: @escaping (String?) -> Void,
         onSkip: @escaping (String, String) -> Void,
         onError: @escaping (Error) -> Void) {
        self.resourceDirectory = resourceDirectory
        self.keyboard = keyboard
        self.textRecognizer = textRecognizer
        self.enabled = enabled
        self.rules = rules
        self.matchThreshold = matchThreshold
        self.recognizesItemName = recognizesItemName
        self.keywordFilterEnabled = keywordFilterEnabled
        self.keywords = keywords
        self.iconOffset = iconOffset
        self.textLeft = textLeft
        self.textRight = textRight
        self.onPick = onPick
        self.onSkip = onSkip
        self.onError = onError
    }
    
    func onDisabled() {
        assets = nil
        cachedSize = nil
        lastPressTime = -.infinity
        lastSkip = nil
    }
    
    func onCapture(_ content: CaptureContent) {
        var skipped: (item: String, rule: String)?
        defer {
            if let skipped, skipped.item != lastSkip?.item || skipped.rule != lastSkip?.rule {
                onSkip(skipped.item, skipped.rule)
            }
            lastSkip = skipped
        }
        guard !isSuppressed() else { return }
        guard let viewport = content.viewport, viewport.width > 0, viewport.height > 0 else {
            return
        }
        let gameScale = viewport.height / 1080
        guard gameScale > 0 else { return }
        if cachedSize != viewport.size {
            do {
                let assetScale = min(gameScale, 1)
                let factor = gameScale / assetScale
                let referenceSize = CGSize(width: viewport.width / factor, height: viewport.height / factor)
                assets = try AutoPickAssets(resourceDirectory: resourceDirectory, viewport: referenceSize)
                cachedSize = viewport.size
            } catch {
                assets = nil
                cachedSize = viewport.size
                onError(error)
            }
        }
        guard let assets else { return }
        let factor = max(gameScale, 1)
        func scaledRegion(_ rect: CGRect?, margin: CGFloat) -> CGRect? {
            guard let rect else { return nil }
            let scaled = CGRect(x: rect.minX * factor, y: rect.minY * factor,
                                width: rect.width * factor, height: rect.height * factor)
                .insetBy(dx: -margin * gameScale, dy: -margin * gameScale)
            return scaled.intersection(CGRect(origin: .zero, size: viewport.size))
        }
        let found: CGRect
        do {
            guard let match = try templateMatcher.find(
                assets.pick, in: content, roi: scaledRegion(assets.pick.roi, margin: 20),
                threshold: matchThreshold, templateScale: gameScale, scaleFactors: Self.scaleFactors
            ) else { return }
            guard try templateMatcher.find(
                assets.excludedKey, in: content, roi: scaledRegion(assets.excludedKey.roi, margin: 10),
                templateScale: gameScale
            ) == nil else {
                return
            }
            found = match.rect
        } catch {
            onError(error)
            return
        }
        let scale = gameScale
        let padding = 4 * scale
        let icon = CGRect(x: found.minX + iconOffset * scale, y: found.minY - padding,
                          width: (textLeft - iconOffset) * scale, height: found.height + 2 * padding)
        let textRect = CGRect(x: found.minX + textLeft * scale, y: found.minY - padding,
                              width: (textRight - textLeft) * scale, height: found.height + 2 * padding)
        let bounds = CGRect(origin: .zero, size: viewport.size)
        guard icon.width > 0, bounds.contains(icon),
              !recognizesItemName || (textRect.width > 0 && bounds.contains(textRect)) else {
            return
        }
        do {
            guard try templateMatcher.find(assets.settings, in: content, roi: icon, templateScale: gameScale) == nil,
                  try templateMatcher.find(assets.chat, in: content, roi: icon, templateScale: gameScale) == nil else {
                return
            }
        } catch {
            onError(error)
            return
        }
        guard content.capturedAt - lastPressTime >= 0.15 else { return }
        var itemName: String?
        if recognizesItemName {
            let frameRect = textRect.offsetBy(dx: viewport.minX, dy: viewport.minY)
            let raw: String
            do {
                raw = try textRecognizer.recognize(content.frame, region: frameRect)
                    .sorted { $0.bounds.minX < $1.bounds.minX }
                    .map(\.text).joined()
            } catch {
                onError(error)
                return
            }
            let name = AutoPickRules.normalize(raw)
            guard !name.isEmpty else { return }
            guard rules.allows(raw) else {
                skipped = (name, "名单规则")
                return
            }
            guard !keywordFilterEnabled || keywords.contains(where: { name.contains($0) }) else {
                skipped = (name, "关键词规则")
                return
            }
            itemName = name
        }
        do {
            try keyboard.press(.f)
            lastPressTime = content.capturedAt
            onPick(itemName)
        } catch {
            onError(error)
        }
    }
}
