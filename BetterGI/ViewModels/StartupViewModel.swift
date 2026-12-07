//
//  StartupViewModel.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import Foundation
import ScreenCaptureKit
import WebKit

@Observable
final class StartupViewModel {
    private let logger: LogViewModel
    private let gateCaptureSource = GateCaptureSource()
    private let cloudCaptureSource = CloudCaptureSource()
    private let cloudDispatcher = TaskDispatcher()
    @ObservationIgnored private var cloudWindow: CloudGameWindowController?
    let automation = AutomationSession()

    private enum CaptureTarget {
        case wine(SCWindow)
        case cloud(WKWebView)
    }

    private var session: (id: UUID, target: CaptureTarget)?
    private var startTask: Task<Void, Never>?
    private var stopTask: Task<Void, Never>?
    
    private(set) var isRefreshing = false
    private(set) var avaliableWindows: [SCWindow] = []
    private(set) var windowError: String?
    
    /// 是否正在定时取帧
    private(set) var isRunning = false
    
    init(logger: LogViewModel) {
        self.logger = logger
    }
    
    var mode = GameRunMode(rawValue: UserDefaults.standard.string(forKey: "startup.runtime") ?? "") ?? .wine {
        didSet {
            guard mode != oldValue else { return }
            UserDefaults.standard.set(mode.rawValue, forKey: "startup.runtime")
            requestStop()
            logger.log("运行方式已切换为\(mode.title)")
        }
    }
    
    var selectedWindowID: CGWindowID? {
        didSet {
            guard selectedWindowID != oldValue else { return }
            if let selectedWindow { logger.log("已选择窗口：\(selectedWindow.title ?? "未命名窗口")") }
            else { logger.log("已取消窗口选择") }
            requestStop()
        }
    }
    var selectedWindow: SCWindow? { avaliableWindows.first { $0.windowID == selectedWindowID } }

    /// 调度器在会话建立时取得当前帧源，后续直接从该帧源读取画面。
    var frameProvider: any FrameProvider {
        switch mode {
        case .wine: gateCaptureSource
        case .cloud: cloudCaptureSource
        }
    }
    
    var isBusy: Bool { startTask != nil || stopTask != nil }
    
    func getOrRefreshAvailableContents() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            avaliableWindows = filterWindows(content.windows)
            if !avaliableWindows.contains(where: { $0.windowID == selectedWindowID }) { selectedWindowID = nil }
            windowError = nil
            logger.log("窗口列表已刷新，共 \(avaliableWindows.count) 个可用窗口", level: avaliableWindows.isEmpty ? .warning : .success)
        } catch {
            avaliableWindows = []
            selectedWindowID = nil
            windowError = "无法读取窗口：\(error.localizedDescription)"
            logger.log(windowError ?? "无法读取窗口", level: .error)
        }
    }
    
    // MARK: - 定时取帧

    func openCloudGame() {
        if cloudWindow == nil {
            cloudWindow = CloudGameWindowController { [weak self] webView in
                guard let self else { return }
                self.cloudWindow = nil
                if case .cloud(let activeWebView) = self.session?.target, activeWebView === webView {
                    self.requestStop()
                }
            }
        }
        cloudWindow?.showWindow(nil)
        cloudWindow?.window?.makeKeyAndOrderFront(nil)
    }

    /// 开始定时取帧，默认 50ms 一帧。
    @MainActor
    func startGate(cloudWebView: WKWebView? = nil) async {
        guard !isRunning, !isBusy else { return }

        let target: CaptureTarget
        switch mode {
        case .wine:
            guard let window = selectedWindow else {
                logger.log("请先选择一个游戏窗口", level: .warning)
                return
            }
            target = .wine(window)
        case .cloud:
            guard let cloudWebView = cloudWebView ?? cloudWindow?.webView else {
                logger.log("请先打开云原神窗口", level: .warning)
                return
            }
            target = .cloud(cloudWebView)
        }

        let id = UUID()
        session = (id, target)
        let task = Task { await startSession(for: target, id: id) }
        startTask = task
        await task.value
    }

    @MainActor
    private func startSession(for target: CaptureTarget, id: UUID) async {
        defer { startTask = nil }
        guard session?.id == id else { return }
        let provider = frameProvider
        let onFailure: @Sendable (String) -> Void = { [weak self] error in
            Task { @MainActor in
                guard let self, self.session?.id == id else { return }
                self.logger.log("截图会话中断：\(error)", level: .error)
                self.requestStop()
            }
        }

        do {
            switch target {
            case .wine(let window):
                try await gateCaptureSource.start(for: window, onFailure: onFailure)
            case .cloud(let webView):
                try await cloudCaptureSource.start(for: webView, onFailure: onFailure)
            }
        } catch {
            guard session?.id == id else { return }
            session = nil
            logger.log("启动截图失败：\(error.localizedDescription)", level: .error)
            return
        }

        guard session?.id == id else { return }
        switch target {
        case .wine(let window):
            automation.start(window: window, provider: provider) { [weak self] message, level in
                self?.logger.log(message, level: level)
            }
        case .cloud:
            cloudDispatcher.start(provider: provider)
        }
        isRunning = true
        logger.log("已开始定时取帧（\(TaskDispatcher.defaultIntervalMilliseconds)ms 一帧）", level: .success)
    }

    /// 停止定时取帧并关闭截图会话。
    @MainActor
    func stopGate() async {
        requestStop()
        await stopTask?.value
    }

    @MainActor
    private func requestStop() {
        guard let session else { return }
        self.session = nil

        let pendingStart = startTask
        stopTask = Task {
            await pendingStart?.value
            do {
                switch session.target {
                case .wine:
                    await automation.stop()
                    try await gateCaptureSource.stop()
                case .cloud:
                    await cloudDispatcher.stop()
                    try await cloudCaptureSource.stop()
                }
            } catch {
                logger.log("关闭截图流失败：\(error.localizedDescription)", level: .error)
            }
            isRunning = false
            stopTask = nil
            logger.log("已停止取帧")
        }
    }

    private func filterWindows(_ windows: [SCWindow]) -> [SCWindow] {
        windows
            .sorted { $0.owningApplication?.applicationName ?? "" < $1.owningApplication?.applicationName ?? "" }
            .filter { $0.owningApplication != nil && $0.owningApplication?.applicationName != "" }
            .filter { $0.owningApplication?.bundleIdentifier != Bundle.main.bundleIdentifier }
    }
}
