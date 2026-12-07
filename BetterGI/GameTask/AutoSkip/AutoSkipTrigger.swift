//
//  AutoSkipTrigger.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreGraphics
import Foundation

/// 前台普通剧情推进。所有状态仅由调度器的串行工作队列访问。
nonisolated final class AutoSkipTrigger: GameTaskTrigger {
    let name = "自动剧情"
    let priority = 40
    var isEnabled: Bool { true }
    
    private let directory: URL
    private let keyboard: KeyboardInput
    private let matcher = TemplateMatcher()
    private let popupRecognizer = AutoSkipPopupRecognizer()
    private let onError: (Error) -> Void
    private let onAction: (String) -> Void
    private var lastAdvanceLog: TimeInterval = -.infinity
    private let suppressPick: LockedValue<Bool>
    private let quickSkip: Bool
    private let selectOptions: Bool
    private let closePopups: Bool
    private let katheryne: KatheryneAutomation
    private var assets: AutoSkipAssets?
    private var lastCheck: TimeInterval = -.infinity
    private var decision = AutoSkipDecision()
    
    init(resourceDirectory: URL, keyboard: KeyboardInput, suppressPick: LockedValue<Bool>, quickSkip: Bool = true, selectOptions: Bool = true, closePopups: Bool = true, claimRewards: Bool = true, redispatch: Bool = true, autoInteract: Bool = false, onAction: @escaping (String) -> Void = { _ in }, onError: @escaping (Error) -> Void) {
        directory = resourceDirectory
        self.keyboard = keyboard
        self.suppressPick = suppressPick
        self.quickSkip = quickSkip
        self.selectOptions = selectOptions
        self.closePopups = closePopups
        self.onError = onError
        self.onAction = onAction
        katheryne = KatheryneAutomation(claimRewards: claimRewards, redispatch: redispatch, autoInteract: autoInteract,
                                        keyboard: keyboard, onAction: onAction)
    }
    
    func onDisabled() {
        assets = nil
        lastCheck = -.infinity
        lastAdvanceLog = -.infinity
        decision.reset()
        katheryne.reset()
        suppressPick.withLock { $0 = false }
    }
    
    func onCapture(_ content: CaptureContent) {
        guard content.capturedAt - lastCheck >= 0.2 else { return }
        lastCheck = content.capturedAt
        guard let viewport = content.viewport else {
            decision.invalidate()
            suppressPick.withLock { $0 = true }
            return
        }
        do {
            if assets?.viewportSize != viewport.size {
                assets = try AutoSkipAssets(resourceDirectory: directory, viewport: viewport.size)
                decision.reset()
            }
            guard let assets else { return }
            if decision.shouldCheckPage(at: content.capturedAt) {
                let isMap = try assets.find(.mapScaleButton, in: content, using: matcher) != nil
                || assets.find(.mapSettingsButton, in: content, using: matcher) != nil
                if isMap {
                    decision.reset()
                    suppressPick.withLock { $0 = true }
                    return
                }
            }
            let playing = try assets.find(.stopAutoButton, in: content, using: matcher) != nil
            if try katheryne.advance(in: content, assets: assets, matcher: matcher, playing: playing, quickSkip: quickSkip) {
                decision.reset()
                suppressPick.withLock { $0 = true }
                return
            }
            if selectOptions, !playing, !decision.shouldCheckPage(at: content.capturedAt),
               try katheryne.interactIfNearby(in: content, assets: assets, matcher: matcher) {
                suppressPick.withLock { $0 = true }
                return
            }
            let dailyIcon = try playing ? assets.find(.dailyRewardIcon, in: content, using: matcher)?.rect : nil
            let expeditionIcon = try playing ? assets.find(.exploreIcon, in: content, using: matcher)?.rect : nil
            let hasOption = try playing && (dailyIcon != nil || expeditionIcon != nil
                                            || assets.find(.optionIcon, in: content, using: matcher) != nil
                                            || assets.find(.exclamationIcon, in: content, using: matcher) != nil)
            var pageClose = false
            var pageExcluded = false
            var popup: CGPoint?
            if closePopups && !playing && decision.shouldCheckPage(at: content.capturedAt) {
                pageClose = try assets.find(.pageClose, in: content, using: matcher) != nil
                if pageClose {
                    pageExcluded = try assets.find(.guidingNotes, in: content, using: matcher) != nil
                    || assets.find(.chatHistory, in: content, using: matcher) != nil
                    || assets.find(.valiantChronicles, in: content, using: matcher) != nil
                } else if let found = popupRecognizer.find(in: content) {
                    switch found { case .item(let point), .character(let point): popup = point }
                }
            }
            let result = decision.evaluate(playing: playing, hasOption: hasOption, pageClose: pageClose,
                                           pageExcluded: pageExcluded, popup: popup, quickSkip: quickSkip,
                                           selectOptions: selectOptions, closePopups: closePopups, at: content.capturedAt)
            suppressPick.withLock { $0 = result.suppressPick }
            if result.action == .selectLastOption,
               try katheryne.chooseOption(in: content, assets: assets, dailyIcon: dailyIcon, expeditionIcon: expeditionIcon) {
                return
            }
            switch result.action {
            case .wait: return
            case .advance: try keyboard.press(.space)
            case .selectLastOption: try keyboard.press(.w)
            case .confirmOption: try keyboard.press(.f)
            case .closePage: try keyboard.press(.escape)
            case .closePopup(let point):
                try keyboard.click(framePoint: CGPoint(x: viewport.minX + point.x, y: viewport.minY + point.y),
                                   frameSize: CGSize(width: content.width, height: content.height))
            }
            decision.didPerform(result.action, at: content.capturedAt)
            switch result.action {
            case .advance:
                if content.capturedAt - lastAdvanceLog >= 3 {
                    lastAdvanceLog = content.capturedAt
                    onAction("已发送空格推进对话")
                }
            case .selectLastOption: onAction("已发送选项导航键")
            case .confirmOption: onAction("已发送选项确认键")
            case .closePage: onAction("已发送关闭弹出页按键")
            case .closePopup: onAction("已点击剧情弹窗")
            case .wait: break
            }
        } catch {
            decision.invalidate()
            suppressPick.withLock { $0 = true }
            onError(error)
        }
    }
}
