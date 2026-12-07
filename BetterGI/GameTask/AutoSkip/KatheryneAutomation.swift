//
//  KatheryneAutomation.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreGraphics
import Foundation

/// 在新的采集帧上确认每一步，期间由本流程独占剧情输入。
nonisolated final class KatheryneAutomation {
    private enum Step {
        case reward, confirmedReward, collect, redispatch, leaveExpeditions
    }
    
    private let claimRewards: Bool
    private let redispatch: Bool
    private let autoInteract: Bool
    private let keyboard: KeyboardInput
    private let onAction: (String) -> Void
    private let options = DialogueOptionRecognizer()
    private let textRecognizer = TextRecognizer(languages: ["zh-Hans", "zh-Hant", "en-US"])
    private var step: Step?
    private var stepStarted: TimeInterval = 0
    private var lastAdvance: TimeInterval = -.infinity
    private var lastMenuCheck: TimeInterval = -.infinity
    private var lastInteractionCheck: TimeInterval = -.infinity
    private var promptMissingSince: TimeInterval?
    private var interacted = false
    private var attemptedReward = false
    private var attemptedExpeditions = false
    
    init(claimRewards: Bool, redispatch: Bool, autoInteract: Bool, keyboard: KeyboardInput,
         onAction: @escaping (String) -> Void) {
        self.claimRewards = claimRewards
        self.redispatch = redispatch
        self.autoInteract = autoInteract
        self.keyboard = keyboard
        self.onAction = onAction
    }
    
    func reset() {
        step = nil
        lastAdvance = -.infinity
        lastMenuCheck = -.infinity
        lastInteractionCheck = -.infinity
        promptMissingSince = nil
        interacted = false
        attemptedReward = false
        attemptedExpeditions = false
    }
    
    func interactIfNearby(in content: CaptureContent, assets: AutoSkipAssets, matcher: TemplateMatcher) throws -> Bool {
        let now = content.capturedAt
        guard autoInteract else {
            attemptedReward = false
            attemptedExpeditions = false
            return false
        }
        guard claimRewards || redispatch, now - lastInteractionCheck >= 0.8,
              let viewport = content.viewport else { return false }
        lastInteractionCheck = now
        let scale = assets.gameScale
        let search = assets.region(.interact)?.insetBy(dx: -20 * scale, dy: -20 * scale)
        if let key = try assets.find(.interact, in: content, using: matcher, roi: search)?.rect {
            let icon = CGRect(x: key.minX + 60 * scale, y: key.minY - 4 * scale,
                              width: 55 * scale, height: key.height + 8 * scale)
            let text = CGRect(x: key.minX + 115 * scale, y: icon.minY,
                              width: 285 * scale, height: icon.height)
            if CGRect(origin: .zero, size: viewport.size).contains(text),
               try assets.find(.chatIcon, in: content, using: matcher, roi: icon) != nil {
                let name = try textRecognizer.recognize(content.frame, region: text.offsetBy(dx: viewport.minX, dy: viewport.minY))
                    .sorted { $0.bounds.minX < $1.bounds.minX }.map(\.text).joined()
                if ["凯瑟琳", "凱瑟琳", "katheryne"].contains(name.lowercased().filter { !$0.isWhitespace }) {
                    promptMissingSince = nil
                    guard !interacted else { return false }
                    try keyboard.press(.f)
                    interacted = true
                    onAction("已与凯瑟琳交谈")
                    return true
                }
            }
        }
        if let since = promptMissingSince, now - since >= 3 {
            interacted = false
            attemptedReward = false
            attemptedExpeditions = false
        } else if promptMissingSince == nil {
            promptMissingSince = now
        }
        return false
    }
    
    /// 专用图标用于定位选项行，橙色文字确认当前有奖励可领取。
    func chooseOption(in content: CaptureContent, assets: AutoSkipAssets, dailyIcon: CGRect?, expeditionIcon: CGRect?) throws -> Bool {
        guard let viewport = content.viewport, let region = assets.region(.optionIcon) else { return false }
        let isKatheryneMenu = dailyIcon != nil || expeditionIcon != nil
        let canClaim = claimRewards && !attemptedReward
        let canRedispatch = redispatch && !attemptedExpeditions
        guard canClaim || canRedispatch else { return isKatheryneMenu }
        if isKatheryneMenu {
            guard content.capturedAt - lastMenuCheck >= 0.6 else { return true }
            lastMenuCheck = content.capturedAt
        }
        let textRegion = CGRect(x: region.minX, y: region.minY, width: viewport.width * 0.95 - region.minX, height: region.height)
        let orange = try options.orangeOptions(in: content, region: textRegion)
        for (enabled, next, icon, keywords) in [
            (canClaim, Step.reward, dailyIcon, ["每日委托", "每日委託", "dailycommission"]),
            (canRedispatch, Step.collect, expeditionIcon, ["探索派遣", "expedition"])
        ] where enabled {
            let found = orange.first { item in
                let text = item.text.lowercased().filter { $0.isLetter }
                guard keywords.contains(where: { text.contains($0) }) else { return false }
                guard let icon else { return true }
                return item.bounds.midX > viewport.minX + icon.maxX
                && abs(item.bounds.midY - viewport.minY - icon.midY) <= 25 * assets.gameScale
            }
            guard let found else { continue }
            try keyboard.click(framePoint: CGPoint(x: found.bounds.midX, y: found.bounds.midY),
                               frameSize: CGSize(width: content.width, height: content.height))
            transition(to: next, at: content.capturedAt)
            if next == .reward { attemptedReward = true } else { attemptedExpeditions = true }
            onAction(next == .reward ? "已选择领取每日委托奖励" : "已选择探索派遣")
            return true
        }
        return isKatheryneMenu
    }
    
    func advance(in content: CaptureContent, assets: AutoSkipAssets, matcher: TemplateMatcher,
                 playing: Bool, quickSkip: Bool) throws -> Bool {
        guard let step, let viewport = content.viewport else { return false }
        let now = content.capturedAt
        let elapsed = now - stepStarted
        let match: (AutoSkipAssets.Key) throws -> CGRect? = { key in
            try assets.find(key, in: content, using: matcher)?.rect
        }
        let timeout: TimeInterval = switch step {
        case .reward, .confirmedReward: 10
        case .collect, .redispatch, .leaveExpeditions: 5
        }
        if elapsed >= timeout {
            self.step = nil
            let message = switch step {
            case .reward, .confirmedReward: "未识别到每日委托奖励弹窗"
            case .collect: "探索派遣未识别到「全部领取」"
            case .redispatch: "探索派遣未识别到「再次派遣」"
            case .leaveExpeditions: "未能确认派遣页面已可退出"
            }
            onAction(message)
            return true
        }
        switch step {
        case .reward, .confirmedReward:
            guard elapsed >= 0.8 else { return true }
            if try match(.primogem) != nil {
                try click(CGPoint(x: viewport.width / 2, y: viewport.height * 5 / 6), in: content, viewport: viewport)
                complete(allowAnotherInteraction: redispatch && !attemptedExpeditions)
                onAction("已关闭每日委托奖励弹窗")
            } else if step == .reward, let confirm = try (match(.rewardConfirm) ?? match(.rewardConfirmAlt)) {
                try click(center(of: confirm), in: content, viewport: viewport)
                transition(to: .confirmedReward, at: now)
                onAction("已确认每日委托提示")
            } else if playing && quickSkip && now - lastAdvance >= 0.3,
                      try match(.optionIcon) == nil, try match(.exclamationIcon) == nil,
                      try match(.dailyRewardIcon) == nil, try match(.exploreIcon) == nil {
                try keyboard.press(.space)
                lastAdvance = now
            }
        case .collect:
            if elapsed >= 0.8, let collect = try match(.collect) {
                try click(center(of: collect), in: content, viewport: viewport)
                transition(to: .redispatch, at: now)
                onAction("探索派遣已点击「全部领取」")
            }
        case .redispatch:
            if elapsed >= 1.1, let re = try match(.re) {
                try click(center(of: re), in: content, viewport: viewport)
                transition(to: .leaveExpeditions, at: now)
                onAction("探索派遣已点击「再次派遣」")
            }
        case .leaveExpeditions:
            guard elapsed >= 0.5, try match(.re) == nil else { return true }
            if !playing {
                guard try match(.pageClose) != nil || match(.pageCloseMain) != nil else { return true }
                try keyboard.press(.escape)
            }
            complete(allowAnotherInteraction: claimRewards && !attemptedReward)
            onAction("已完成重新派遣流程")
        }
        return true
    }
    
    private func transition(to step: Step, at time: TimeInterval) {
        self.step = step
        stepStarted = time
    }
    
    private func complete(allowAnotherInteraction: Bool) {
        step = nil
        interacted = !allowAnotherInteraction
        promptMissingSince = nil
    }
    
    private func center(of rect: CGRect) -> CGPoint {
        CGPoint(x: rect.midX, y: rect.midY)
    }
    
    private func click(_ point: CGPoint, in content: CaptureContent, viewport: CGRect) throws {
        try keyboard.click(framePoint: CGPoint(x: viewport.minX + point.x, y: viewport.minY + point.y),
                           frameSize: CGSize(width: content.width, height: content.height))
    }
}
