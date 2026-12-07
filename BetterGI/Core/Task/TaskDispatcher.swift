//
//  TaskDispatcher.swift
//  BetterGI
//
//  Created by 鸳汐 on 2026/12/7.
//

import Foundation
import QuartzCore

/// 一次调度会话的统计。
nonisolated struct DispatchStats: Sendable {
    /// 实际执行了多少帧
    var ticks = 0
    /// 因上一帧未完成而丢弃的帧数
    var dropped = 0
    /// 取不到画面的次数
    var noFrame = 0
    /// 单帧处理累计耗时（毫秒）
    var totalMilliseconds = 0.0
    /// 单帧处理峰值耗时（毫秒）
    var maxMilliseconds = 0.0

    var averageMilliseconds: Double {
        ticks == 0 ? 0 : totalMilliseconds / Double(ticks)
    }
}

/// 定时取最新帧，按优先级分发给注册的触发器。
nonisolated final class TaskDispatcher: @unchecked Sendable {
    static let defaultIntervalMilliseconds = 50

    private let timerQueue = DispatchQueue(label: "BetterGI.task.timer", qos: .userInitiated)
    private let workQueue = DispatchQueue(
        label: "BetterGI.task.work",
        qos: .userInitiated
    )
    private let gate = WorkGate()
    private let triggers = LockedValue<[TriggerSlot]>([])
    private let stats = LockedValue(DispatchStats())
    /// 游戏区域检测：结果只在窗口尺寸变化时改变，内部有节流与确认机制
    private var viewportDetector = GameViewportDetector()

    private var timer: DispatchSourceTimer?
    private var provider: FrameProvider?
    private var interval: TimeInterval = 0.05
    private var frameIndex = 0

    /// 一个触发器实例，以及它上一帧的启用状态
    nonisolated private final class TriggerSlot {
        let trigger: GameTaskTrigger
        var isActive = false

        init(_ trigger: GameTaskTrigger) {
            self.trigger = trigger
        }
    }

    /// 当前统计
    var snapshot: DispatchStats { stats.withLock { $0 } }

    /// 注册触发器。同一实例重复注册无效，列表按优先级从高到低排列
    func register(_ trigger: GameTaskTrigger) {
        triggers.withLock { slots in
            guard !slots.contains(where: { $0.trigger === trigger }) else { return }
            slots.append(TriggerSlot(trigger))
            slots.sort { $0.trigger.priority > $1.trigger.priority }
        }
    }

    /// 仅在 stop() 完成后调用，确保停用回调已在工作队列执行。
    @MainActor
    func unregisterAfterStop(_ trigger: GameTaskTrigger) {
        precondition(timer == nil)
        triggers.withLock { $0.removeAll { $0.trigger === trigger } }
    }

    /// 开始调度；重复调用无效
    /// - Parameters:
    ///   - provider: 帧来源，每帧向它取最新画面
    ///   - intervalMilliseconds: 调度间隔，默认 50ms
    @MainActor
    func start(
        provider: FrameProvider,
        intervalMilliseconds: Int = TaskDispatcher.defaultIntervalMilliseconds
    ) {
        guard timer == nil else { return }

        self.provider = provider
        interval = TimeInterval(max(1, intervalMilliseconds)) / 1000
        frameIndex = 0
        viewportDetector = GameViewportDetector()
        stats.withLock { $0 = DispatchStats() }

        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(
            deadline: .now(),
            repeating: .milliseconds(max(1, intervalMilliseconds)),
            leeway: .milliseconds(1)
        )
        timer.setEventHandler { @Sendable [weak self] in
            guard let self else { return }

            // 上一帧还没处理完：丢弃本帧，不排队
            guard self.gate.tryEnter() else {
                self.stats.withLock { $0.dropped += 1 }
                return
            }

            // 定时器只负责「到点」，实际工作放到工作队列
            self.workQueue.async {
                defer { self.gate.exit() }
                self.tick()
            }
        }
        timer.resume()
        self.timer = timer
    }

    /// 停止调度，并等待在途的一帧结束。
    @MainActor
    func stop() async {
        guard let timer else { return }
        timer.cancel()
        // 先等定时器停止提交，再让串行工作队列处理完在途帧和停用回调。
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            timerQueue.async {
                self.workQueue.async {
                    let slots = self.triggers.withLock { $0 }
                    for slot in slots where slot.isActive {
                        slot.isActive = false
                        slot.trigger.onDisabled()
                    }
                    continuation.resume()
                }
            }
        }
        provider = nil
        self.timer = nil
    }

    // MARK: - 每帧

    private func tick() {
        let begin = CACurrentMediaTime()
        guard let provider else { return }

        let active = synchronizeTriggers()

        guard let frame = provider.capture() else {
            stats.withLock {
                $0.ticks += 1
                $0.noFrame += 1
            }
            return
        }

        // 游戏区域检测：还没定位到之前为 nil，触发器应跳过需要坐标的识别
        let viewport = viewportDetector.update(with: frame, now: begin)

        let content = CaptureContent(
            frame: frame,
            frameIndex: frameIndex,
            interval: interval,
            capturedAt: begin,
            viewport: viewport
        )
        frameIndex += 1

        for trigger in active {
            trigger.onCapture(content)
        }

        let cost = (CACurrentMediaTime() - begin) * 1000
        stats.withLock {
            $0.ticks += 1
            $0.totalMilliseconds += cost
            $0.maxMilliseconds = max($0.maxMilliseconds, cost)
        }
    }

    /// 按各触发器的 `isEnabled` 算出本帧要跑的列表，状态变化时回调
    private func synchronizeTriggers() -> [GameTaskTrigger] {
        let slots = triggers.withLock { $0 }
        var active: [GameTaskTrigger] = []
        for slot in slots {
            let shouldRun = slot.trigger.isEnabled
            if shouldRun != slot.isActive {
                slot.isActive = shouldRun
                if shouldRun {
                    slot.trigger.onEnabled()
                } else {
                    slot.trigger.onDisabled()
                }
            }
            if shouldRun {
                active.append(slot.trigger)
            }
        }
        return active
    }
}
