//
//  OpenCVFrame.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreVideo
import Foundation
import opencv2

/// 将 BGRA 像素缓冲区复制到 OpenCV，保留每行的填充字节。
nonisolated enum OpenCVFrame {
    static func copy(_ frame: CVPixelBuffer) -> Mat? {
        guard CVPixelBufferGetPixelFormatType(frame) == kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(frame, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(frame, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(frame) else { return nil }
        let width = CVPixelBufferGetWidth(frame), height = CVPixelBufferGetHeight(frame)
        let stride = CVPixelBufferGetBytesPerRow(frame)
        let data = Data(bytes: base, count: stride * height)
        // 克隆以确保 Mat 持有独立的像素数据。
        return Mat(rows: Int32(height), cols: Int32(width), type: CvType.make(0, channels: 4), data: data, step: stride).clone()
    }
}
