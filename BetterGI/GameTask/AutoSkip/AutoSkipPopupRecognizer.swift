//
//  AutoSkipPopupRecognizer.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreGraphics
import Foundation
import opencv2

/// 在 1080p 标准画布上复用上游的颜色和轮廓条件；返回游戏画面内的点击位置。
nonisolated struct AutoSkipPopupRecognizer {
    nonisolated enum Popup { case item(CGPoint), character(CGPoint) }
    
    func find(in content: CaptureContent) -> Popup? {
        guard let viewport = content.viewport, viewport.width > 0, viewport.height > 0,
              let frame = OpenCVFrame.copy(content.frame) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: content.width, height: content.height)
        let area = viewport.integral
        guard bounds.contains(area) else { return nil }
        let crop = frame.submat(roi: Rect2i(x: Int32(area.minX), y: Int32(area.minY), width: Int32(area.width), height: Int32(area.height)))
        let bgr = Mat(), canvas = Mat()
        Imgproc.cvtColor(src: crop, dst: bgr, code: .COLOR_BGRA2BGR)
        Imgproc.resize(src: bgr, dst: canvas, dsize: Size2i(width: 1920, height: 1080), fx: 0, fy: 0, interpolation: InterpolationFlags.INTER_AREA.rawValue)
        let scaleX = viewport.width / 1920, scaleY = viewport.height / 1080
        let triangle = canvas.submat(roi: Rect2i(x: 945, y: 980, width: 30, height: 80))
        let hsv = Mat(), yellow = Mat(), blue = Mat(), mask = Mat()
        Imgproc.cvtColor(src: triangle, dst: hsv, code: .COLOR_BGR2HSV)
        Core.inRange(src: hsv, lowerb: Scalar(0, 240, 229), upperb: Scalar(25, 255, 255), dst: yellow)
        Core.inRange(src: hsv, lowerb: Scalar(90, 156, 145), upperb: Scalar(99, 208, 253), dst: blue)
        Core.bitwise_or(src1: yellow, src2: blue, dst: mask)
        for points in contours(mask) {
            let polygon = simplify(points)
            guard polygon.count == 3 else { continue }
            let area = polygonArea(points)
            guard area >= 10, area <= 50 else { continue }
            let x = points.map(\.x).reduce(0, +) / CGFloat(points.count)
            let y = points.map(\.y).reduce(0, +) / CGFloat(points.count)
            return .item(CGPoint(x: (945 + x) * scaleX, y: (980 + y) * scaleY))
        }
        // 按上游条件填补头像遮挡，再检查由两种背景色组成的横幅。
        Imgproc.rectangle(img: canvas, rec: Rect2i(x: 240, y: 395, width: 300, height: 50), color: Scalar(229, 241, 245), thickness: -1)
        Imgproc.rectangle(img: canvas, rec: Rect2i(x: 290, y: 660, width: 210, height: 40), color: Scalar(101, 82, 74), thickness: -1)
        let colors = Mat(), light = Mat(), dark = Mat(), combined = Mat(), closed = Mat(), opened = Mat()
        Imgproc.cvtColor(src: canvas, dst: colors, code: .COLOR_BGR2HSV)
        Core.inRange(src: colors, lowerb: Scalar(18, 16, 234), upperb: Scalar(27, 19, 250), dst: light)
        Core.inRange(src: colors, lowerb: Scalar(101, 57, 95), upperb: Scalar(118, 85, 106), dst: dark)
        Core.bitwise_or(src1: light, src2: dark, dst: combined)
        let kernel = Imgproc.getStructuringElement(shape: .MORPH_RECT, ksize: Size2i(width: 21, height: 21))
        Imgproc.morphologyEx(src: combined, dst: closed, op: .MORPH_CLOSE, kernel: kernel)
        Imgproc.morphologyEx(src: closed, dst: opened, op: .MORPH_OPEN, kernel: kernel)
        for points in contours(opened) where !points.isEmpty {
            guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
                  let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { continue }
            let w = maxX - minX + 1, h = maxY - minY + 1
            let ratio = w * h / (1920 * 1080)
            guard ratio > 0.24, ratio < 0.3, w / h >= 5.6, w / h <= 7.2,
                  minY > 324, maxY < 756 else { continue }
            let rect = Rect2i(x: Int32(minX), y: Int32(minY), width: Int32(w), height: Int32(h))
            guard Core.countNonZero(src: light.submat(roi: rect)) > 0,
                  Core.countNonZero(src: dark.submat(roi: rect)) > 0 else { continue }
            return .character(CGPoint(x: 100 * scaleX, y: 100 * scaleY))
        }
        return nil
    }
    
    private func contours(_ mask: Mat) -> [[CGPoint]] {
        let result = NSMutableArray(), hierarchy = Mat()
        Imgproc.findContours(image: mask, contours: result, hierarchy: hierarchy, mode: .RETR_EXTERNAL, method: .CHAIN_APPROX_SIMPLE)
        return (result as? [[Point2i]] ?? []).map { $0.map { CGPoint(x: Int($0.x), y: Int($0.y)) } }
    }
    
    private func polygonArea(_ points: [CGPoint]) -> CGFloat {
        guard points.count >= 3 else { return 0 }
        return abs(points.indices.reduce(CGFloat.zero) { sum, i in
            let a = points[i], b = points[(i + 1) % points.count]
            return sum + a.x * b.y - b.x * a.y
        }) / 2
    }
    
    private func simplify(_ points: [CGPoint]) -> [CGPoint] {
        guard points.count > 3 else { return points }
        let perimeter = points.indices.reduce(CGFloat.zero) { sum, i in
            let a = points[i], b = points[(i + 1) % points.count]
            return sum + hypot(a.x - b.x, a.y - b.y)
        }
        var result = points
        while result.count > 3 {
            let distances = result.indices.map { i -> CGFloat in
                let a = result[(i + result.count - 1) % result.count], b = result[i], c = result[(i + 1) % result.count]
                let length = hypot(c.x - a.x, c.y - a.y)
                return length == 0 ? 0 : abs((c.x-a.x)*(a.y-b.y) - (a.x-b.x)*(c.y-a.y)) / length
            }
            guard let min = distances.min(), min <= perimeter * 0.04, let index = distances.firstIndex(of: min) else { break }
            result.remove(at: index)
        }
        return result
    }
}
