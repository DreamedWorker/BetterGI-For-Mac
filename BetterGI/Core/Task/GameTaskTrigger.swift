//
//  GameTaskTrigger.swift
//  BetterGI
//
//  Created by 鸳汐 on 2026/12/7.
//

import Foundation

/// 每帧执行一次的实时任务。
nonisolated protocol GameTaskTrigger: AnyObject {
    /// 名称，用于日志
    var name: String { get }

    /// 执行优先级，越大越先执行
    var priority: Int { get }

    /// 当前是否启用。调度器每帧读取，实现里直接读配置，不要缓存
    var isEnabled: Bool { get }

    /// 停用 → 启用时调用，用于重置状态、加载素材
    func onEnabled()

    /// 启用 → 停用时调用，用于清理状态
    func onDisabled()

    /// 拿到一帧后调用
    func onCapture(_ content: CaptureContent)
}

extension GameTaskTrigger {
    nonisolated func onEnabled() {}
    nonisolated func onDisabled() {}
}
