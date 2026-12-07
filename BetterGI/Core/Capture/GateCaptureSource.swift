//
//  GateCaptureSource.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import Foundation
import CoreVideo
import ScreenCaptureKit

nonisolated final class GateCaptureSource: NSObject, FrameProvider, SCStreamOutput, SCStreamDelegate {
    private struct Session {
        let stream: SCStream
        let onFailure: @Sendable (String) -> Void
        var latest: CVImageBuffer?
        var failed = false
    }

    private let session = LockedValue<Session?>(nil)
    private let queue = DispatchQueue(
        label: "BetterGI.ScreenCaptureManager.output",
        qos: .userInteractive
    )

    @MainActor
    func start(for window: SCWindow, onFailure: @escaping @Sendable (String) -> Void) async throws {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        let scaleFactor = captureScale(for: window)
        config.width = max(
            1,
            Int(window.frame.width * CGFloat(scaleFactor))
        )
        config.height = max(
            1,
            Int(window.frame.height * CGFloat(scaleFactor))
        )
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.minimumFrameInterval = CMTime(value: 1, timescale: 20)
        config.queueDepth = 3
        config.showsCursor = false
        config.capturesAudio = false
        config.ignoreShadowsSingleWindow = true
        config.shouldBeOpaque = true
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        session.withLock { $0 = Session(stream: stream, onFailure: onFailure) }
        do {
            try await stream.startCapture()
        } catch {
            session.withLock { $0 = nil }
            try? stream.removeStreamOutput(self, type: .screen)
            throw error
        }
    }
    
    @MainActor
    func stop() async throws {
        let ended = session.withLock { current in
            let ended = current
            current = nil
            return ended
        }
        guard let ended else { return }
        defer { try? ended.stream.removeStreamOutput(self, type: .screen) }
        if !ended.failed {
            try await ended.stream.stopCapture()
        }
    }
    
    func capture() -> CVImageBuffer? {
        session.withLock { $0?.latest }
    }
    
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else { return }
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
        let status = (attachments?.first?[.status] as? Int).flatMap(SCFrameStatus.init(rawValue:))
        
        if status == .idle { return }
        session.withLock { current in
            guard let active = current, active.stream === stream, !active.failed else { return }
            current?.latest = CMSampleBufferGetImageBuffer(sampleBuffer)
        }
    }
    
    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        let onFailure = session.withLock { current -> (@Sendable (String) -> Void)? in
            guard let active = current, active.stream === stream, !active.failed else { return nil }
            current?.failed = true
            current?.latest = nil
            return active.onFailure
        }
        onFailure?(error.localizedDescription)
    }
    
    /// 采集分辨率跟随窗口所在屏幕的像素密度：Retina 屏上按物理像素采集。
    /// 同时限制最长边，避免超大窗口每帧的数据量过大。
    @MainActor
    private func captureScale(for window: SCWindow) -> Double {
        let frame = window.frame
        guard let primaryScreen = NSScreen.screens.first else { return 1 }
        
        // SCWindow.frame 以主屏左上角为原点，NSScreen.frame 以主屏左下角为原点。
        let cocoaFrame = CGRect(
            x: frame.minX,
            y: primaryScreen.frame.maxY - frame.maxY,
            width: frame.width,
            height: frame.height
        )
        func overlapArea(_ screen: NSScreen) -> CGFloat {
            let overlap = screen.frame.intersection(cocoaFrame)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        let screen = NSScreen.screens.max { overlapArea($0) < overlapArea($1) }
        let backingScale = Double(screen?.backingScaleFactor ?? 1)
        
        let longestSide = Double(max(frame.width, frame.height))
        guard longestSide > 0 else { return backingScale }
        return max(0.5, min(backingScale, 2560 / longestSide))
    }
}

extension GateCaptureSource {
    struct Configuration {
        /// 目标帧率
        var framesPerSecond: Int = 20
        
        /// 输出分辨率缩放倍率
        var scaleFactor: Double = 1.0
        
        /// Stream 缓冲队列深度
        var queueDepth: Int = 3
        
        /// 是否显示鼠标指针
        var showsCursor: Bool = false
    }
}
