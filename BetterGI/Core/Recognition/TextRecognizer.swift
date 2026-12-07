//
//  TextRecognizer.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import Vision

/// Vision 文字识别结果；矩形以输入像素缓冲区左上角为原点。
nonisolated struct RecognizedText {
    let text: String
    let confidence: Float
    let bounds: CGRect
}

/// 同步识别像素缓冲区中的文字。调用方应在后台队列执行。
nonisolated struct TextRecognizer {
    let languages: [String]
    let usesLanguageCorrection: Bool
    let recognitionLevel: VNRequestTextRecognitionLevel
    
    init(languages: [String] = [], usesLanguageCorrection: Bool = false,
         recognitionLevel: VNRequestTextRecognitionLevel = .accurate) {
        self.languages = languages
        self.usesLanguageCorrection = usesLanguageCorrection
        self.recognitionLevel = recognitionLevel
    }
    
    /// `region` 使用缓冲区像素坐标，原点在左上角；nil 表示整张图。
    func recognize(_ frame: CVPixelBuffer, region: CGRect? = nil) throws -> [RecognizedText] {
        let width = CGFloat(CVPixelBufferGetWidth(frame))
        let height = CGFloat(CVPixelBufferGetHeight(frame))
        let imageBounds = CGRect(x: 0, y: 0, width: width, height: height)
        guard width > 0, height > 0 else { throw RecognitionError.invalidRegion }
        let area = region ?? imageBounds
        guard !area.isNull, !area.isInfinite, area.width > 0, area.height > 0,
              imageBounds.contains(area) else { throw RecognitionError.invalidRegion }
        
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = recognitionLevel
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = usesLanguageCorrection
        // Vision 的归一化坐标以左下角为原点。
        request.regionOfInterest = CGRect(x: area.minX / width, y: (height - area.maxY) / height,
                                          width: area.width / width, height: area.height / height)
        try VNImageRequestHandler(cvPixelBuffer: frame, orientation: .up).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = observation.boundingBox
            return RecognizedText(text: candidate.string, confidence: candidate.confidence,
                                  bounds: CGRect(x: box.minX * width, y: (1 - box.maxY) * height,
                                                 width: box.width * width, height: box.height * height))
        }
    }
    
    nonisolated enum RecognitionError: Error {
        case invalidRegion
    }
}
