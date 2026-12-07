//
//  FrameProvider.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import Foundation
import CoreVideo

/// 帧来源
nonisolated protocol FrameProvider: AnyObject {
    /// 取最新一帧；没有可用帧时返回 nil（对应 Capture() 返回 null）
    func capture() -> CVImageBuffer?
}
