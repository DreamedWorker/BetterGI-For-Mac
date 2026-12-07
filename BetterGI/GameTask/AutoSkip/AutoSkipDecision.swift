//
//  AutoSkipDecision.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreGraphics
import Foundation

/// 根据当前帧的识别结果决定动作，不执行输入或访问画面。
nonisolated struct AutoSkipDecision {
    nonisolated enum Action: Equatable {
        case wait, advance, selectLastOption, confirmOption, closePage, closePopup(CGPoint)
    }
    
    nonisolated struct Result {
        let action: Action
        let suppressPick: Bool
    }
    
    private var lastPlaying: TimeInterval = -.infinity
    private var lastAction: TimeInterval = -.infinity
    private var confirmations = 0
    private var pendingOption = false
    private var pageSeenAt: TimeInterval?
    private var popupSeen: (CGPoint, TimeInterval)?
    
    func shouldCheckPage(at time: TimeInterval) -> Bool {
        time - lastPlaying <= 10
    }
    
    mutating func reset() { self = Self() }
    
    /// 丢失画面、识别失败或视口变化时不能沿用待确认的选项。
    mutating func invalidate() {
        confirmations = 0
        pendingOption = false
        pageSeenAt = nil
        popupSeen = nil
    }
    
    mutating func evaluate(playing: Bool, hasOption: Bool, pageClose: Bool = false, pageExcluded: Bool = false, popup: CGPoint? = nil, quickSkip: Bool = true, selectOptions: Bool = true, closePopups: Bool = true, at time: TimeInterval) -> Result {
        guard playing else {
            confirmations = 0
            pendingOption = false
            let recent = shouldCheckPage(at: time)
            guard closePopups else {
                pageSeenAt = nil
                popupSeen = nil
                return Result(action: .wait, suppressPick: recent)
            }
            if recent, !pageClose, !pageExcluded, let point = popup {
                if let (previous, since) = popupSeen, hypot(previous.x - point.x, previous.y - point.y) < 10 {
                    if time - since >= 0.2 && time - lastAction >= 1 {
                        return Result(action: .closePopup(point), suppressPick: true)
                    }
                } else { popupSeen = (point, time) }
                pageSeenAt = nil
                return Result(action: .wait, suppressPick: true)
            }
            popupSeen = nil
            guard recent, pageClose, !pageExcluded else {
                pageSeenAt = nil
                return Result(action: .wait, suppressPick: recent)
            }
            if pageSeenAt == nil { pageSeenAt = time }
            let ready = time - (pageSeenAt ?? time) >= 0.2 && time - lastAction >= 1
            return Result(action: ready ? .closePage : .wait, suppressPick: true)
        }
        pageSeenAt = nil
        popupSeen = nil
        lastPlaying = time
        confirmations += 1
        guard confirmations >= 2, time - lastAction >= 0.3 else {
            return Result(action: .wait, suppressPick: true)
        }
        if hasOption {
            guard selectOptions else {
                pendingOption = false
                return Result(action: .wait, suppressPick: true)
            }
            return Result(action: pendingOption ? .confirmOption : .selectLastOption, suppressPick: true)
        }
        pendingOption = false
        return Result(action: quickSkip ? .advance : .wait, suppressPick: true)
    }
    
    /// 只有输入成功后才提交状态，失败时不会错误地进入下一步。
    mutating func didPerform(_ action: Action, at time: TimeInterval) {
        switch action {
        case .wait: break
        case .advance:
            pendingOption = false
            lastAction = time
        case .selectLastOption:
            pendingOption = true
            lastAction = time
        case .confirmOption:
            pendingOption = false
            lastAction = time + 0.7
        case .closePage:
            pageSeenAt = nil
            lastAction = time
        case .closePopup:
            popupSeen = nil
            lastPlaying = time
            lastAction = time
        }
    }
}
