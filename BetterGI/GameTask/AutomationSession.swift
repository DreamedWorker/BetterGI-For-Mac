//
//  AutomationSession.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import Foundation
import ScreenCaptureKit

/// 组织与一次采集会话绑定的实时任务，不依赖界面。
@MainActor
final class AutomationSession {
    /// 默认关闭；启用后使用随应用提供的上游默认拾取白名单。
    var autoPickEnabled = UserDefaults.standard.bool(forKey: "autoPick.enabled")
    var autoSkipEnabled = UserDefaults.standard.bool(forKey: "autoSkip.enabled")
    private let dispatcher = TaskDispatcher()
    private var autoPick: AutoPickTrigger?
    private var autoSkip: AutoSkipTrigger?
    private let suppressPick = LockedValue(false)
    private var generation = UUID()
    private var reportedErrors: Set<String> = []
    
    func start(window: SCWindow, provider: FrameProvider, log: @escaping @MainActor (String, LogEntry.Level) -> Void) {
        generation = UUID()
        reportedErrors.removeAll()
        let current = generation
        if autoSkipEnabled {
            if let owner = window.owningApplication, let root = Bundle.main.resourceURL?.appendingPathComponent("Resource", isDirectory: true) {
                let keyboard = KeyboardInput(windowID: window.windowID, processID: owner.processID)
                let defaults = UserDefaults.standard
                let trigger = AutoSkipTrigger(
                    resourceDirectory: root,
                    keyboard: keyboard,
                    suppressPick: suppressPick,
                    quickSkip: defaults.object(forKey: "autoSkip.quickSkip") as? Bool ?? true,
                    selectOptions: defaults.object(forKey: "autoSkip.selectOptions") as? Bool ?? true,
                    closePopups: defaults.object(forKey: "autoSkip.closePopups") as? Bool ?? true,
                    claimRewards: defaults.object(forKey: "autoSkip.claimDailyRewards") as? Bool ?? true,
                    redispatch: defaults.object(forKey: "autoSkip.redispatchExpeditions") as? Bool ?? true,
                    autoInteract: defaults.bool(forKey: "autoSkip.interactWithKatheryne"),
                    onAction: { [weak self] message in
                        Task { @MainActor [weak self] in
                            guard self?.generation == current else { return }
                            log("自动剧情：\(message)", .info)
                        }
                    }) { [weak self] error in
                        let message = error.localizedDescription
                        Task { @MainActor [weak self] in
                            guard let self, self.generation == current, self.reportedErrors.insert("自动剧情：" + message).inserted else { return }
                            log("自动剧情：\(message)", .error)
                        }
                    }
                autoSkip = trigger
                dispatcher.register(trigger)
                log("自动剧情已启用", .info)
            } else {
                log("自动剧情启动失败：找不到目标进程或资源目录", .error)
            }
        }
        if autoPickEnabled {
            do {
                guard let owner = window.owningApplication, let root = Bundle.main.resourceURL?.appendingPathComponent("Resource", isDirectory: true) else {
                    throw SetupError.missingResources
                }
                let mode = AutoPickMode(rawValue: UserDefaults.standard.string(forKey: "autoPick.mode") ?? "") ?? .whitelist
                let listURL = root.appendingPathComponent("GameTasks/AutoPick/" + mode.fileName)
                let items = Set(try JSONDecoder().decode([String].self, from: Data(contentsOf: listURL)))
                guard !items.isEmpty else { throw SetupError.emptyList }
                let keyboard = KeyboardInput(windowID: window.windowID, processID: owner.processID)
                let defaults = UserDefaults.standard
                let storedThreshold = defaults.object(forKey: "autoPick.matchThreshold") as? Double ?? 0.75
                let threshold = storedThreshold.isFinite ? min(0.95, max(0.6, storedThreshold)) : 0.75
                let recognizeName = defaults.object(forKey: "autoPick.recognizesItemName") as? Bool ?? true
                let filterKeywords = defaults.bool(forKey: "autoPick.keywordFilterEnabled")
                let keywords = AutoPickRules.parseKeywords(defaults.string(forKey: "autoPick.keywords") ?? "")
                let includeKey = mode == .whitelist ? "autoPick.whitelist.include" : "autoPick.blacklist.include"
                let excludeKey = mode == .whitelist ? "autoPick.whitelist.exclude" : "autoPick.blacklist.exclude"
                let include = AutoPickRules.parseList(defaults.string(forKey: includeKey) ?? "")
                let exclude = AutoPickRules.parseList(defaults.string(forKey: excludeKey) ?? "")
                let fuzzy = mode == .blacklist ? Array(AutoPickRules.parseList(defaults.string(forKey: "autoPick.blacklist.fuzzy") ?? "")) : []
                let rules = AutoPickRules(mode: mode, items: items, customInclude: include, customExclude: exclude, fuzzyExclude: fuzzy)
                let trigger = AutoPickTrigger(
                    resourceDirectory: root,
                    keyboard: keyboard, enabled: { true },
                    rules: rules,
                    matchThreshold: threshold,
                    recognizesItemName: recognizeName,
                    keywordFilterEnabled: filterKeywords,
                    keywords: keywords,
                    iconOffset: 60,
                    textLeft: 115,
                    textRight: 400,
                    onPick: { [weak self] itemName in
                        Task { @MainActor [weak self] in
                            guard self?.generation == current else { return }
                            let message = itemName.map { "拾取「\($0)」" } ?? "已发送拾取键"
                            log(message, .success)
                        }
                    }, onSkip: { [weak self] itemName, rule in
                        Task { @MainActor [weak self] in
                            guard self?.generation == current else { return }
                            log("跳过「\(itemName)」（\(rule)）", .info)
                        }
                    }) { [weak self] error in
                        let message = error.localizedDescription
                        Task { @MainActor [weak self] in
                            guard let self, self.generation == current, self.reportedErrors.insert(message).inserted else { return }
                            log("自动拾取：\(message)", .error)
                        }
                    }
                let suppression = suppressPick
                trigger.isSuppressed = { suppression.withLock { $0 } }
                autoPick = trigger
                dispatcher.register(trigger)
            } catch {
                log("自动拾取启动失败：\(error.localizedDescription)", .error)
            }
        }
        dispatcher.start(provider: provider)
    }
    
    func stop() async {
        generation = UUID()
        await dispatcher.stop()
        if let autoSkip {
            dispatcher.unregisterAfterStop(autoSkip)
            self.autoSkip = nil
        }
        if let autoPick {
            dispatcher.unregisterAfterStop(autoPick)
            self.autoPick = nil
        }
    }
    
    private enum SetupError: LocalizedError {
        case missingResources, emptyList
        var errorDescription: String? {
            switch self {
            case .missingResources: return "找不到目标进程或资源目录"
            case .emptyList: return "默认拾取名单为空"
            }
        }
    }
}
