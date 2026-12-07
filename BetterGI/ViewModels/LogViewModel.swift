//
//  LogViewModel.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import Foundation

@Observable
final class LogViewModel {
    private(set) var logs: [LogEntry] = []
    
    func log(_ message: String, level: LogEntry.Level = .info) {
        logs.append(LogEntry(date: Date(), level: level, message: message))
        if logs.count > 300 { logs.removeFirst(logs.count - 300) }
    }
    
    func clearLogs() { logs.removeAll() }
}
