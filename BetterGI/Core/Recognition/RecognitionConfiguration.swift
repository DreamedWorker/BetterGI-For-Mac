//
//  RecognitionConfiguration.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreGraphics
import Foundation

/// 任务目录中的 Recognition.json。坐标相对于游戏画面，基准分辨率为 1920×1080。
nonisolated struct RecognitionConfiguration: Decodable {
    let version: Int?
    let vars: [String: String]?
    let regions: [String: String]?
    let templates: [String: String]?
    let objects: [String: Object]

    nonisolated struct Object: Decodable {
        let name: String?
        let type: String
        let template: String?
        let roi: String?
        let draw: Bool?
        let threshold: Double?
        let templateMode: String?
        let use3Channels: Bool?
        let templateMatchMode: String?
        let useMask: Bool?
        let maskColor: String?
        let drawColor: String?
        let drawWidth: Double?
        let maxMatchCount: Int?
        let useBinaryMatch: Bool?
        let binaryThreshold: Int?
        let colorCode: String?
        let lowerColor: [Double]?
        let upperColor: [Double]?
        let matchCount: Int?
        let ocrEngine: String?
        let replace: [String: [String]]?
        let allContains: [String]?
        let oneContains: [String]?
        let regex: [String]?
        let text: String?
        let reference: Reference?
        let search: Search?

        nonisolated struct Reference: Decodable {
            let size: [Int]?
            let bbox: String?
        }
        
        nonisolated struct Search: Decodable {
            let anchor: String?
            let box: String?
            let expand: [Int]?
            let expandPercent: [Double]?
        }
    }

    /// 按当前游戏画面解析对象。识别参数保留在 config 中，供识别实现使用。
    func resolve(_ key: String, viewport: CGSize, taskDirectory: URL) throws -> ResolvedObject {
        guard let config = objects[key] else { throw Error.invalid("找不到识别对象: \(key)") }
        guard viewport.width > 0, viewport.height > 0 else { throw Error.invalid("画面尺寸无效") }
        guard ["TemplateMatch", "ColorMatch", "OcrMatch", "Ocr", "ColorRangeAndOcr"].contains(config.type) else {
            throw Error.unsupported("识别类型 \(config.type)")
        }
        func alias(_ value: String, table: [String: String]?) throws -> String {
            var result = value.trimmingCharacters(in: .whitespacesAndNewlines)
            var seen = Set<String>()
            while result.hasPrefix("@") {
                let name = String(result.dropFirst())
                guard seen.insert(name).inserted else { throw Error.invalid("别名循环引用: \(name)") }
                guard let next = table?[name] else { throw Error.invalid("找不到别名: \(name)") }
                result = next.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return result
        }
        func rectangle(_ value: String?) throws -> CGRect? {
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return try RectangleExpression(alias(value, table: regions), width: Double(viewport.width), height: Double(viewport.height), expressions: vars ?? [:]).evaluate()
        }
        var url: URL?
        var templateName: String?
        if config.type == "TemplateMatch" {
            guard let template = config.template, !template.isEmpty else { throw Error.invalid("对象 \(key) 缺少模板") }
            let path = try alias(template, table: templates)
            guard !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else { throw Error.invalid("模板路径无效: \(path)") }
            let candidate = taskDirectory.appendingPathComponent("1920x1080", isDirectory: true).appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: candidate.path) else { throw Error.invalid("模板不存在: \(candidate.path)") }
            url = candidate
            templateName = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        }
        let referenceSize: CGSize?
        if let size = config.reference?.size {
            guard size.count == 2 else { throw Error.invalid("reference.size 必须包含两个数字") }
            referenceSize = CGSize(width: size[0], height: size[1])
        } else { referenceSize = nil }
        let resolvedName = config.name.flatMap { $0.isEmpty ? nil : $0 } ?? templateName ?? key
        return try ResolvedObject(name: resolvedName, config: config, templateURL: url,
                                  roi: rectangle(config.roi), referenceSize: referenceSize,
                                  referenceBoundingBox: rectangle(config.reference?.bbox),
                                  referenceSearchBox: rectangle(config.search?.box))
    }

    nonisolated struct ResolvedObject {
        let name: String
        let config: Object
        let templateURL: URL?
        let roi: CGRect?
        let referenceSize: CGSize?
        let referenceBoundingBox: CGRect?
        let referenceSearchBox: CGRect?
    }

    nonisolated enum Error: Swift.Error, LocalizedError {
        case invalid(String)
        case unsupported(String)
        var errorDescription: String? {
            switch self { case .invalid(let message): return message; case .unsupported(let message): return "暂不支持: \(message)" }
        }
    }

    static func load(from url: URL) throws -> Self {
        let data = try Data(contentsOf: url)
        // 拒绝尚未实现的字段，避免把复杂配置静默当作默认值处理。
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Error.invalid("配置根节点必须是对象")
        }
        let unknownRoot = Set(root.keys).subtracting(["version", "vars", "regions", "templates", "objects"])
        guard unknownRoot.isEmpty else { throw Error.unsupported("配置字段 \(unknownRoot.sorted().joined(separator: ", "))") }
        if let objects = root["objects"] as? [String: Any] {
            for (key, value) in objects {
                guard let object = value as? [String: Any] else { throw Error.invalid("对象 \(key) 格式无效") }
                let unknown = Set(object.keys).subtracting(["name", "type", "template", "roi", "draw", "threshold", "templateMode", "use3Channels", "templateMatchMode", "useMask", "maskColor", "drawColor", "drawWidth", "maxMatchCount", "useBinaryMatch", "binaryThreshold", "colorCode", "lowerColor", "upperColor", "matchCount", "ocrEngine", "replace", "allContains", "oneContains", "regex", "text", "reference", "search"])
                guard unknown.isEmpty else { throw Error.unsupported("对象 \(key) 的字段 \(unknown.sorted().joined(separator: ", "))") }
            }
        }
        let configuration = try JSONDecoder().decode(Self.self, from: data)
        if let version = configuration.version, version != 1 { throw Error.unsupported("配置版本 \(version)") }
        return configuration
    }
}

/// 解析配置中使用的算术表达式，避免执行任意代码。
private nonisolated struct RectangleExpression {
    private let input: [Character]
    private let variables: [String: Double]
    private let expressions: [String: String]
    private var resolving: Set<String> = []
    private var index = 0

    init(_ text: String, width: Double, height: Double, expressions: [String: String] = [:]) {
        input = Array(text.filter { !$0.isWhitespace })
        self.expressions = expressions
        variables = ["cw": width, "ch": height, "cx": 0, "cy": 0, "s": min(width / 1920, 1)]
    }

    func evaluate() throws -> CGRect {
        var parser = self
        let start = parser.index
        while parser.index < parser.input.count, parser.input[parser.index].isLetter { parser.index += 1 }
        let function = String(parser.input[start..<parser.index])
        try parser.consume("(")
        var args = [try parser.expression()]
        while parser.take(",") { args.append(try parser.expression()) }
        try parser.consume(")")
        guard parser.index == parser.input.count, args.allSatisfy(\.isFinite) else { throw RecognitionConfiguration.Error.invalid("矩形表达式无效") }
        let cw = variables["cw"]!, ch = variables["ch"]!
        if function == "rect", args.count == 4 {
            return CGRect(x: args[0].rounded(.toNearestOrEven), y: args[1].rounded(.toNearestOrEven), width: args[2].rounded(.toNearestOrEven), height: args[3].rounded(.toNearestOrEven))
        }
        let one = ["cutLeft", "cutRight", "cutTop", "cutBottom"]
        let two = ["cutLeftTop", "cutRightTop", "cutLeftBottom", "cutRightBottom"]
        guard (one.contains(function) && args.count == 1) || (two.contains(function) && args.count == 2) else {
            throw RecognitionConfiguration.Error.unsupported("矩形函数 \(function)")
        }
        let horizontal = function.contains("Left") || function.contains("Right")
        let vertical = function.contains("Top") || function.contains("Bottom")
        let rx = horizontal ? args[0] : 1
        let ry = vertical ? args[horizontal ? 1 : 0] : 1
        let x = function.contains("Right") ? (cw * (1 - rx)).rounded(.towardZero) : 0
        let y = function.contains("Bottom") ? (ch * (1 - ry)).rounded(.towardZero) : 0
        return CGRect(x: x, y: y, width: (cw * rx).rounded(.towardZero), height: (ch * ry).rounded(.towardZero))
    }

    private mutating func consume(_ text: String) throws {
        for character in text {
            guard index < input.count, input[index] == character else { throw RecognitionConfiguration.Error.invalid("ROI 表达式语法错误") }
            index += 1
        }
    }
    private mutating func take(_ character: Character) -> Bool {
        guard index < input.count, input[index] == character else { return false }
        index += 1
        return true
    }
    private mutating func expression() throws -> Double {
        var value = try term()
        while true {
            if take("+") { value += try term() }
            else if take("-") { value -= try term() }
            else { return value }
        }
    }
    private mutating func term() throws -> Double {
        var value = try factor()
        while true {
            if take("*") { value *= try factor() }
            else if take("/") {
                let divisor = try factor()
                guard divisor != 0 else { throw RecognitionConfiguration.Error.invalid("ROI 表达式除以零") }
                value /= divisor
            } else { return value }
        }
    }
    private mutating func factor() throws -> Double {
        if take("-") { return try -factor() }
        if take("+") { return try factor() }
        if take("(") { let value = try expression(); try consume(")"); return value }
        let start = index
        while index < input.count, input[index].isLetter || input[index].isNumber || input[index] == "." { index += 1 }
        guard start < index else { throw RecognitionConfiguration.Error.invalid("ROI 表达式缺少数值") }
        let token = String(input[start..<index])
        if let source = expressions[token] {
            guard !resolving.contains(token) else { throw RecognitionConfiguration.Error.invalid("变量循环引用: \(token)") }
            var nested = RectangleExpression(source, width: variables["cw"]!, height: variables["ch"]!, expressions: expressions)
            nested.resolving = resolving.union([token])
            let value = try nested.expression()
            guard nested.index == nested.input.count, value.isFinite else { throw RecognitionConfiguration.Error.invalid("变量表达式无效: \(token)") }
            return value
        }
        guard let value = variables[token] ?? Double(token) else { throw RecognitionConfiguration.Error.unsupported("ROI 变量 \(token)") }
        return value
    }
}

extension RecognitionConfiguration.ResolvedObject {
    /// 将参考画布搜索配置转换为当前整张游戏画面的搜索区域与模板尺寸。
    /// 局部裁剪图不具备参考画布的全局坐标语义，调用方必须传入完整画面。
    nonisolated func searchRegion(viewport: CGSize) throws -> (roi: CGRect?, templateSize: CGSize?) {
        if let roi, roi != .zero { return (roi, nil) }
        guard viewport.width > 0, viewport.height > 0 else { throw RecognitionConfiguration.Error.invalid("画面尺寸无效") }
        guard let size = referenceSize, let bbox = referenceBoundingBox else {
            if referenceSize != nil || referenceBoundingBox != nil || config.search != nil {
                throw RecognitionConfiguration.Error.invalid("参考搜索需要 reference.size 和 reference.bbox")
            }
            return (nil, nil)
        }
        guard size.width > 0, size.height > 0, bbox.width > 0, bbox.height > 0 else { throw RecognitionConfiguration.Error.invalid("参考画布尺寸无效") }
        let scale = min(viewport.width / size.width, viewport.height / size.height)
        let anchor = config.search?.anchor ?? "Auto"
        var ax: CGFloat = 0, ay: CGFloat = 0
        switch anchor {
        case "Auto":
            ax = bbox.midX < size.width * 0.4 ? 0 : (bbox.midX > size.width * 0.6 ? 1 : 0.5)
            ay = bbox.midY < size.height * 0.4 ? 0 : (bbox.midY > size.height * 0.6 ? 1 : 0.5)
        case "TopLeft": break
        case "TopRight": ax = 1
        case "BottomLeft": ay = 1
        case "BottomRight": ax = 1; ay = 1
        case "Center": ax = 0.5; ay = 0.5
        default: throw RecognitionConfiguration.Error.invalid("无效的搜索锚点: \(anchor)")
        }
        let ox = (viewport.width - size.width * scale) * ax
        let oy = (viewport.height - size.height * scale) * ay
        let source = referenceSearchBox ?? bbox
        guard source.width > 0, source.height > 0 else { throw RecognitionConfiguration.Error.invalid("搜索框尺寸无效") }
        func round(_ n: CGFloat) -> CGFloat { n.rounded(.toNearestOrEven) }
        let left = round(ox + source.minX * scale), top = round(oy + source.minY * scale)
        let right = max(left + 1, round(ox + source.maxX * scale))
        let bottom = max(top + 1, round(oy + source.maxY * scale))
        var margins: [CGFloat]
        if let ratio = config.search?.expandPercent {
            guard [1, 2, 4].contains(ratio.count), ratio.allSatisfy({ $0.isFinite && $0 >= 0 }) else { throw RecognitionConfiguration.Error.invalid("search.expandPercent 必须包含 1、2 或 4 个非负有限数字") }
            let r = ratio.count == 1 ? [ratio[0], ratio[0], ratio[0], ratio[0]] : (ratio.count == 2 ? [ratio[0], ratio[1], ratio[0], ratio[1]] : ratio)
            margins = [viewport.width * r[0], viewport.height * r[1], viewport.width * r[2], viewport.height * r[3]]
        } else if let expand = config.search?.expand, expand.count == 2 {
            margins = [CGFloat(expand[0]), CGFloat(expand[1]), CGFloat(expand[0]), CGFloat(expand[1])]
        } else { margins = [10, 10, 10, 10] }
        func clamp(_ n: CGFloat, _ maxValue: CGFloat) -> CGFloat { round(max(0, min(maxValue, n))) }
        let l = clamp(left - margins[0], viewport.width), t = clamp(top - margins[1], viewport.height)
        let r = clamp(right + margins[2], viewport.width), b = clamp(bottom + margins[3], viewport.height)
        let rect = CGRect(x: l, y: t, width: max(0, r-l), height: max(0, b-t))
        let templateSize = CGSize(width: max(1, round(bbox.width * scale)), height: max(1, round(bbox.height * scale)))
        guard rect.width > 0, rect.height > 0, config.type != "TemplateMatch" || (rect.width >= templateSize.width && rect.height >= templateSize.height) else { throw RecognitionConfiguration.Error.invalid("搜索区域为空或小于模板") }
        return (rect, templateSize)
    }
}
