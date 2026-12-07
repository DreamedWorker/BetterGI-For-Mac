//
//  LockedValue.swift
//  BetterGI
//
//  Created by 鸢汐 on 2026/12/7.
//

import Foundation

/// 互斥容器：把所有可变状态收进锁里，避免数据竞争。
nonisolated final class LockedValue<T> {
    private var _value: T
    private let _lock = NSLock()

    init(_ value: T) {
        _value = value
    }

    /// 在锁内读写
    func withLock<R>(_ body: (inout T) -> R) -> R {
        _lock.lock()
        defer { _lock.unlock() }
        return body(&_value)
    }
}
