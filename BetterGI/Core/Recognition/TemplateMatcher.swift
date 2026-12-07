//
//  TemplateMatcher.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreGraphics
import CoreVideo
import Foundation
import opencv2

/// 使用 OpenCV 在游戏画面中匹配模板。实例应在同一串行队列使用。
nonisolated final class TemplateMatcher {
    nonisolated struct Match {
        let rect: CGRect
        let score: Double
    }
    
    nonisolated enum MatchError: LocalizedError {
        case invalidFrame, invalidTemplate, unsupportedConfiguration
        var errorDescription: String? {
            switch self {
            case .invalidFrame: return "截图格式或搜索区域无效"
            case .invalidTemplate: return "无法读取模板图片或模板配置无效"
            case .unsupportedConfiguration: return "暂不支持该模板匹配配置"
            }
        }
    }
    
    private struct Key: Hashable {
        let url: URL
        let width: Int
        let height: Int
        let color: Bool
    }
    
    private var originals: [URL: Mat] = [:]
    private var templates: [Key: Mat] = [:]
    
    func find(_ object: RecognitionConfiguration.ResolvedObject, in content: CaptureContent,
              roi override: CGRect? = nil, threshold: Double? = nil, templateScale: CGFloat? = nil,
              scaleFactors: [CGFloat] = [1]) throws -> Match? {
        guard let viewport = content.viewport, let url = object.templateURL,
              object.config.type == "TemplateMatch" else { throw MatchError.invalidTemplate }
        let config = object.config
        guard (config.useMask != true || config.maskColor == "#000000"), config.useBinaryMatch != true,
              config.templateMode == nil || config.templateMode == "Color" else { throw MatchError.unsupportedConfiguration }
        let method: TemplateMatchModes
        switch config.templateMatchMode ?? "CCoeffNormed" {
        case "CCoeffNormed": method = .TM_CCOEFF_NORMED
        case "CCoeff": method = .TM_CCOEFF
        case "CCorr": method = .TM_CCORR
        case "CCorrNormed": method = .TM_CCORR_NORMED
        case "SqDiff": method = .TM_SQDIFF
        case "SqDiffNormed": method = .TM_SQDIFF_NORMED
        default: throw MatchError.unsupportedConfiguration
        }
        let search = try object.searchRegion(viewport: viewport.size)
        let area = override ?? search.roi ?? CGRect(origin: .zero, size: viewport.size)
        let frameBounds = CGRect(x: 0, y: 0, width: content.width, height: content.height)
        let pixelBounds = viewport.integral.intersection(frameBounds)
        let frameArea = area.offsetBy(dx: viewport.minX, dy: viewport.minY).integral.intersection(pixelBounds)
        guard !frameArea.isEmpty, !frameArea.isNull else { return nil }
        guard let frame = OpenCVFrame.copy(content.frame) else { throw MatchError.invalidFrame }
        let source = frame.submat(roi: Rect2i(x: Int32(frameArea.minX), y: Int32(frameArea.minY),
                                              width: Int32(frameArea.width), height: Int32(frameArea.height)))
        let isColor = config.use3Channels == true
        let converted = Mat()
        Imgproc.cvtColor(src: source, dst: converted, code: isColor ? .COLOR_BGRA2BGR : .COLOR_BGRA2GRAY)
        let original: Mat
        if let cached = originals[url] {
            original = cached
        } else {
            original = Imgcodecs.imread(filename: url.path)
            guard !original.empty() else { throw MatchError.invalidTemplate }
            originals[url] = original
        }
        // 1080p 以上先缩小搜索图，保留模板原有的细笔画。
        let work: Mat
        if let templateScale, templateScale > 1, search.templateSize == nil {
            work = Mat()
            let width = max(1, Int32((frameArea.width / templateScale).rounded()))
            let height = max(1, Int32((frameArea.height / templateScale).rounded()))
            Imgproc.resize(src: converted, dst: work, dsize: Size2i(width: width, height: height),
                           fx: 0, fy: 0, interpolation: InterpolationFlags.INTER_AREA.rawValue)
        } else {
            work = converted
        }
        let scale = min(templateScale ?? viewport.width / 1920, 1)
        let size = search.templateSize ?? CGSize(width: CGFloat(original.cols()) * scale, height: CGFloat(original.rows()) * scale)
        let xScale = frameArea.width / CGFloat(work.cols())
        let yScale = frameArea.height / CGFloat(work.rows())
        let minimumScore = threshold ?? config.threshold ?? 0.8
        var best: Match?
        for factor in scaleFactors {
            let width = max(1, Int((size.width * factor).rounded()))
            let height = max(1, Int((size.height * factor).rounded()))
            guard width <= work.cols(), height <= work.rows(),
                  let match = match(work, original: original, url: url, width: width, height: height,
                                    isColor: isColor, method: method, useMask: config.useMask == true),
                  best.map({ match.score > $0.score }) ?? true else { continue }
            best = match
        }
        guard let best, best.score >= minimumScore else { return nil }
        return Match(rect: CGRect(x: frameArea.minX - viewport.minX + best.rect.minX * xScale,
                                  y: frameArea.minY - viewport.minY + best.rect.minY * yScale,
                                  width: best.rect.width * xScale, height: best.rect.height * yScale),
                     score: best.score)
    }
    
    private func match(_ work: Mat, original: Mat, url: URL, width w: Int, height h: Int,
                       isColor: Bool, method: TemplateMatchModes, useMask: Bool) -> Match? {
        let key = Key(url: url, width: w, height: h, color: isColor)
        let template: Mat
        if let cached = templates[key] { template = cached }
        else {
            let resized = Mat()
            Imgproc.resize(src: original, dst: resized, dsize: Size2i(width: Int32(w), height: Int32(h)), fx: 0, fy: 0,
                           interpolation: (w < original.cols() || h < original.rows() ? InterpolationFlags.INTER_AREA : InterpolationFlags.INTER_LINEAR).rawValue)
            if isColor { template = resized }
            else { template = Mat(); Imgproc.cvtColor(src: resized, dst: template, code: .COLOR_BGR2GRAY) }
            templates[key] = template
        }
        let result = Mat()
        if useMask {
            let black = Mat(), originalMask = Mat(), mask = Mat()
            Core.inRange(src: original, lowerb: Scalar(0, 0, 0), upperb: Scalar(0, 0, 0), dst: black)
            Core.bitwise_not(src: black, dst: originalMask)
            Imgproc.resize(src: originalMask, dst: mask, dsize: Size2i(width: Int32(w), height: Int32(h)), fx: 0, fy: 0, interpolation: InterpolationFlags.INTER_NEAREST.rawValue)
            guard Core.countNonZero(src: mask) > 0 else { return nil }
            Imgproc.matchTemplate(image: work, templ: template, result: result, method: method, mask: mask)
        } else {
            Imgproc.matchTemplate(image: work, templ: template, result: result, method: method)
        }
        if method == .TM_SQDIFF || method == .TM_CCOEFF || method == .TM_CCORR {
            Core.normalize(src: result, dst: result, alpha: 0, beta: 1, norm_type: .NORM_MINMAX)
        }
        let extremes = Core.minMaxLoc(result)
        let isDifference = method == .TM_SQDIFF || method == .TM_SQDIFF_NORMED
        let rawScore = isDifference ? extremes.minVal : extremes.maxVal
        let score = isDifference ? 1 - rawScore : rawScore
        let point = isDifference ? extremes.minLoc : extremes.maxLoc
        guard score.isFinite else { return nil }
        return Match(rect: CGRect(x: Int(point.x), y: Int(point.y), width: w, height: h), score: score)
    }
}
