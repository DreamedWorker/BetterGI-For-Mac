//
//  AutoSkipAssets.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import CoreGraphics
import Foundation

/// 一组与游戏画面尺寸绑定的普通剧情识别资源。坐标均相对游戏画面左上角。
/// 画面尺寸变化时必须重新创建；不包含邀约专用资源。
nonisolated struct AutoSkipAssets {
    nonisolated enum Key: String, CaseIterable {
        case stopAutoButton = "StopAutoButton", disabledUiButton = "DisabledUiButton"
        case playingText = "PlayingText", chatIcon = "ChatIcon", optionIcon = "OptionIcon"
        case dailyRewardIcon = "DailyRewardIcon", exploreIcon = "ExploreIcon"
        case exclamationIcon = "ExclamationIcon", pageClose = "PageClose", cook = "Cook"
        case pageCloseMain = "PageCloseMain", collect = "Collect", re = "Re"
        case rewardConfirm = "RewardConfirm", rewardConfirmAlt = "RewardConfirmAlt", interact = "F"
        case primogem = "Primogem", submitExclamationIcon = "SubmitExclamationIcon"
        case submitGoods = "SubmitGoods", guidingNotes = "GuidingNotes"
        case chatHistory = "ChatHistory", valiantChronicles = "ValiantChronicles", chatExit = "ChatExit"
        case mapScaleButton = "MapScaleButton", mapSettingsButton = "MapSettingsButton"
    }
    
    let viewportSize: CGSize
    /// 1920×1080 模板到当前游戏画面的缩放比例。
    let gameScale: CGFloat
    private let roiScale: CGFloat
    private let objects: [Key: RecognitionConfiguration.ResolvedObject]
    
    init(resourceDirectory: URL, viewport: CGSize) throws {
        guard viewport.width.isFinite, viewport.height.isFinite,
              viewport.width > 0, viewport.height > 0 else {
            throw RecognitionConfiguration.Error.invalid("画面尺寸无效")
        }
        viewportSize = viewport
        gameScale = viewport.height / 1080
        // 表达式的 s 在 1 处截断。大画面先按 1080p 解析，再把 ROI 映射回来；
        // 模板由 TemplateMatcher 使用 gameScale 处理，不能再手动放大一次。
        roiScale = max(gameScale, 1)
        let referenceViewport = CGSize(width: viewport.width / roiScale, height: viewport.height / roiScale)
        let directory = resourceDirectory.appendingPathComponent("GameTasks/AutoSkip", isDirectory: true)
        let config = try RecognitionConfiguration.load(from: directory.appendingPathComponent("Recognition.json"))
        var resolved: [Key: RecognitionConfiguration.ResolvedObject] = [:]
        for key in Key.allCases where key != .mapScaleButton && key != .mapSettingsButton && key != .interact {
            resolved[key] = try config.resolve(key.rawValue, viewport: referenceViewport, taskDirectory: directory)
        }
        let mapDirectory = resourceDirectory.appendingPathComponent("GameTasks/QuickTeleport", isDirectory: true)
        let mapConfig = try RecognitionConfiguration.load(from: mapDirectory.appendingPathComponent("Recognition.json"))
        for key in [Key.mapScaleButton, .mapSettingsButton] {
            resolved[key] = try mapConfig.resolve(key.rawValue, viewport: referenceViewport, taskDirectory: mapDirectory)
        }
        let pickDirectory = resourceDirectory.appendingPathComponent("GameTasks/AutoPick", isDirectory: true)
        let pickConfig = try RecognitionConfiguration.load(from: pickDirectory.appendingPathComponent("Recognition.json"))
        resolved[.interact] = try pickConfig.resolve(Key.interact.rawValue, viewport: referenceViewport, taskDirectory: pickDirectory)
        objects = resolved
    }
    
    /// OCR 等非模板识别使用的画面内区域；nil 表示配置没有限定区域。
    func region(_ key: Key) -> CGRect? {
        guard let rect = objects[key]?.roi else { return nil }
        return CGRect(x: rect.minX * roiScale, y: rect.minY * roiScale,
                      width: rect.width * roiScale, height: rect.height * roiScale)
        .intersection(CGRect(origin: .zero, size: viewportSize))
    }
    
    /// 使用资源配置的阈值和尺寸匹配。返回矩形相对游戏画面，而不是截图或屏幕。
    /// 带 reference 的资源由匹配器按参考框计算尺寸，普通资源按画面高度缩放。
    func find(_ key: Key, in content: CaptureContent, using matcher: TemplateMatcher, roi: CGRect? = nil) throws -> TemplateMatcher.Match? {
        guard content.viewport?.size == viewportSize, let object = objects[key],
              object.config.type == "TemplateMatch" else {
            throw RecognitionConfiguration.Error.invalid("识别资源类型或画面尺寸不匹配")
        }
        return try matcher.find(object, in: content, roi: roi ?? region(key), templateScale: gameScale)
    }
}
