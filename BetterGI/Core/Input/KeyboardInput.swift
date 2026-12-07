//
//  KeyboardInput.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import AppKit
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// macOS 物理键位，不受当前输入法或键盘布局影响。
nonisolated enum GameKey: UInt16 {
    case a = 0, s = 1, d = 2, f = 3, h = 4, g = 5, z = 6, x = 7, c = 8, v = 9
    case b = 11, q = 12, w = 13, e = 14, r = 15, y = 16, t = 17
    case one = 18, two = 19, three = 20, four = 21, six = 22, five = 23
    case nine = 25, seven = 26, eight = 28, zero = 29
    case o = 31, u = 32, i = 34, p = 35, l = 37, j = 38, k = 40, n = 45, m = 46
    case enter = 36, tab = 48, space = 49, delete = 51, escape = 53
    case left = 123, right = 124, down = 125, up = 126
}

/// 向当前前台窗口发送键盘事件。调用方应绑定采集时选中的窗口。
nonisolated final class KeyboardInput {
    nonisolated enum InputError: LocalizedError {
        case permissionDenied, targetNotForeground, eventCreationFailed, invalidPosition
        var errorDescription: String? {
            switch self {
            case .permissionDenied: return "没有发送键盘事件的辅助功能权限"
            case .targetNotForeground: return "目标窗口不是前台窗口"
            case .eventCreationFailed: return "无法创建键盘事件"
            case .invalidPosition: return "鼠标位置或窗口尺寸无效"
            }
        }
    }
    
    private let releaseQueue = DispatchQueue(label: "BetterGI.input.keyboard", qos: .userInteractive)
    private let windowID: CGWindowID
    private let processID: pid_t
    
    init(windowID: CGWindowID, processID: pid_t) {
        self.windowID = windowID
        self.processID = processID
    }
    
    /// 发送一对按下和抬起事件；不切换窗口，不向后台窗口发送输入。
    func press(_ key: GameKey) throws {
        guard CGPreflightPostEventAccess() else { throw InputError.permissionDenied }
        guard isTargetForeground() else { throw InputError.targetNotForeground }
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: key.rawValue, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key.rawValue, keyDown: false) else {
            throw InputError.eventCreationFailed
        }
        down.post(tap: .cghidEventTap)
        // 一旦发出按下，就必须发出抬起，防止焦点切换时留下按住的键。
        releaseQueue.asyncAfter(deadline: .now() + .milliseconds(50), execute: DispatchWorkItem {
            up.post(tap: .cghidEventTap)
        })
    }
    
    /// 将窗口截图中的像素坐标映射到屏幕坐标，再向前台窗口发送单击。
    func click(framePoint: CGPoint, frameSize: CGSize) throws {
        guard CGPreflightPostEventAccess() else { throw InputError.permissionDenied }
        guard isTargetForeground() else { throw InputError.targetNotForeground }
        guard frameSize.width > 0, frameSize.height > 0,
              frameSize.width.isFinite, frameSize.height.isFinite,
              framePoint.x.isFinite, framePoint.y.isFinite,
              CGRect(origin: .zero, size: frameSize).contains(framePoint),
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
              let window = windows.first(where: { ($0[kCGWindowNumber as String] as? NSNumber)?.uint32Value == windowID }),
              let dictionary = window[kCGWindowBounds as String] as? [String: Any],
              let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
              bounds.width > 0, bounds.height > 0 else { throw InputError.invalidPosition }
        let point = CGPoint(x: bounds.minX + framePoint.x * bounds.width / frameSize.width,
                            y: bounds.minY + framePoint.y * bounds.height / frameSize.height)
        guard let source = CGEventSource(stateID: .combinedSessionState),
              let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else {
            throw InputError.eventCreationFailed
        }
        down.post(tap: .cghidEventTap)
        releaseQueue.asyncAfter(deadline: .now() + .milliseconds(50), execute: DispatchWorkItem {
            up.post(tap: .cghidEventTap)
        })
    }
    
    private func isTargetForeground() -> Bool {
        guard NSRunningApplication(processIdentifier: processID)?.isActive == true,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let frontWindow = windows.first { window in
            guard (window[kCGWindowLayer as String] as? Int) == 0,
                  (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == processID,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let dictionary = window[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary) else { return false }
            return bounds.width >= 200 && bounds.height >= 150
        }
        return (frontWindow?[kCGWindowNumber as String] as? NSNumber)?.uint32Value == windowID
    }
}
