//
//  CloudCaptureSource.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import AppKit
import CoreVideo
import ScreenCaptureKit
import WebKit

nonisolated final class CloudCaptureSource: FrameProvider {
    private enum CaptureError: LocalizedError {
        case alreadyActive
        case webViewNotVisible
        case windowUnavailable

        var errorDescription: String? {
            switch self {
            case .alreadyActive: "云原神取帧已启动或正在切换状态。"
            case .webViewNotVisible: "请先将云原神网页放入可见窗口。"
            case .windowUnavailable: "无法获取云原神窗口的画面。"
            }
        }
    }

    private let source = GateCaptureSource()
    private let isReady = LockedValue(false)
    @MainActor private var startup: Task<Void, Error>?
    @MainActor private var isStopping = false

    /// 在 WKWebView 加入可见窗口后启动。
    @MainActor
    func start(for webView: WKWebView, onFailure: @escaping @Sendable (String) -> Void) async throws {
        guard startup == nil, !isStopping, !isReady.withLock({ $0 }) else {
            throw CaptureError.alreadyActive
        }
        let task = Task {
            try Task.checkCancellation()
            guard let window = webView.window, window.isVisible,
                  let windowID = CGWindowID(exactly: window.windowNumber) else {
                throw CaptureError.webViewNotVisible
            }
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            try Task.checkCancellation()
            guard let captureWindow = content.windows.first(where: { $0.windowID == windowID }) else {
                throw CaptureError.windowUnavailable
            }
            guard webView.window === window, window.isVisible else {
                throw CaptureError.webViewNotVisible
            }
            try await source.start(for: captureWindow, onFailure: onFailure)
        }
        startup = task
        defer { startup = nil }
        try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
        if Task.isCancelled || task.isCancelled {
            try? await stop()
            throw CancellationError()
        }
        isReady.withLock { $0 = true }
    }

    @MainActor
    func stop() async throws {
        guard !isStopping else { return }
        isStopping = true
        defer { isStopping = false }
        isReady.withLock { $0 = false }
        if let startup {
            startup.cancel()
            // 等待原生流完成启动，再执行停止，避免两个操作同时作用于同一个流。
            _ = await startup.result
        }
        try await source.stop()
    }

    func capture() -> CVImageBuffer? {
        isReady.withLock { ready in ready ? source.capture() : nil }
    }
}
