//
//  StartupViewModel.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import Foundation
import ScreenCaptureKit

@Observable
final class StartupViewModel {
    private let logger: LogViewModel
    
    private var sessionID: UUID?
    private var startTask: Task<Void, Never>?
    private var stopTask: Task<Void, Never>?
    
    private(set) var isRefreshing = false
    private(set) var avaliableWindows: [SCWindow] = []
    private(set) var windowError: String?
    
    /// 是否正在定时取帧
    private(set) var isRunning = false
    
    init(logger: LogViewModel) {
        self.logger = logger
    }
    
    var mode = GameRunMode(rawValue: UserDefaults.standard.string(forKey: "startup.runtime") ?? "") ?? .wine {
        didSet {
            guard mode != oldValue else { return }
            UserDefaults.standard.set(mode.rawValue, forKey: "startup.runtime")
            //requestStop()
            logger.log("运行方式已切换为\(mode.title)")
        }
    }
    
    var selectedWindowID: CGWindowID? {
        didSet {
            guard selectedWindowID != oldValue else { return }
            if let selectedWindow { logger.log("已选择窗口：\(selectedWindow.title ?? "未命名窗口")") }
            else { logger.log("已取消窗口选择") }
            //requestStop()
        }
    }
    var selectedWindow: SCWindow? { avaliableWindows.first { $0.windowID == selectedWindowID } }
    
    var isBusy: Bool { startTask != nil || stopTask != nil }
}
