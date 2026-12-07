//
//  CaptureContent.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreGraphics
import CoreVideo
import Foundation
import QuartzCore

/// 调度器交付给触发器的一帧画面。
///
/// 所有触发器共享同一帧，互相之间不消费内容。
nonisolated struct CaptureContent: @unchecked Sendable {
    /// 采集到的像素缓冲区（BGRA），在本次回调期间有效
    let frame: CVImageBuffer

    /// 帧序号，从 0 开始，每次启动重新计数
    let frameIndex: Int

    /// 调度间隔（秒）
    let interval: TimeInterval

    /// 本轮开始的时刻（`CACurrentMediaTime`）
    let capturedAt: TimeInterval

    /// 游戏画面在采集画面中的区域（像素，原点左上角）。
    let viewport: CGRect?

    /// 采集画面宽度（像素）
    var width: Int { CVPixelBufferGetWidth(frame) }

    /// 采集画面高度（像素）
    var height: Int { CVPixelBufferGetHeight(frame) }

    /// 游戏画面相对 1080p 的缩放比例；还没有游戏区域时为 `nil`
    var gameScale: Double? {
        guard let viewport, viewport.height > 0 else { return nil }
        return viewport.height / 1080
    }
}
