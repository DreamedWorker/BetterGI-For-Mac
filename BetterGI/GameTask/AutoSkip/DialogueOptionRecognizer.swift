//
//  DialogueOptionRecognizer.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreGraphics
import Foundation
import opencv2

/// 识别对话选项文字，并按上游的颜色范围判断是否为橙色奖励选项。
nonisolated struct DialogueOptionRecognizer {
    private let textRecognizer = TextRecognizer(languages: ["zh-Hans", "zh-Hant", "en-US"])
    
    func orangeOptions(in content: CaptureContent, region: CGRect) throws -> [RecognizedText] {
        guard let viewport = content.viewport, let frame = OpenCVFrame.copy(content.frame) else {
            throw TemplateMatcher.MatchError.invalidFrame
        }
        let frameBounds = CGRect(x: 0, y: 0, width: content.width, height: content.height)
        let area = region.offsetBy(dx: viewport.minX, dy: viewport.minY).intersection(frameBounds)
        guard !area.isNull, !area.isEmpty else { return [] }
        let texts = try textRecognizer.recognize(content.frame, region: area)
        return texts.filter { item in
            let rect = item.bounds.integral.intersection(frameBounds)
            guard !rect.isNull, !rect.isEmpty else { return false }
            let crop = frame.submat(roi: Rect2i(x: Int32(rect.minX), y: Int32(rect.minY), width: Int32(rect.width), height: Int32(rect.height)))
            let bgr = Mat(), mask = Mat()
            Imgproc.cvtColor(src: crop, dst: bgr, code: .COLOR_BGRA2BGR)
            Core.inRange(src: bgr, lowerb: Scalar(48, 195, 243), upperb: Scalar(55, 205, 255), dst: mask)
            return Double(Core.countNonZero(src: mask)) / (rect.width * rect.height) > 0.06
        }
    }
}
