//
//  WorkGate.swift
//  BetterGI
//
//  Created by 鸳汐 on 2026/11/25.
//

import Foundation

/// 工作闸门
///
/// 同一时刻只有一帧在处理：进入失败说明上一帧还没跑完，本帧应当直接丢弃，而不是排队等待。
nonisolated final class WorkGate: @unchecked Sendable {
    private let semaphore = DispatchSemaphore(value: 1)

    /// 非阻塞进入；返回 false 表示已有帧在处理
    func tryEnter() -> Bool {
        semaphore.wait(timeout: .now()) == .success
    }

    func exit() {
        semaphore.signal()
    }
}
