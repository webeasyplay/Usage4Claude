//
//  PacingCalculator.swift
//  Usage4Claude
//
//  Created by Claude Code on 2026-02-28.
//  Copyright © 2025 f-is-h. All rights reserved.
//

import Foundation

// MARK: - Pace Status

/// 配速状態
enum PaceStatus {
    /// 配速正常（在閾值範圍內）
    case onTrack
    /// 用太慢，額度快浪費了
    case underPacing
    /// 用太快，會提前耗盡
    case overPacing
    /// 無法計算（resetsAt 為 nil 或週期已到期）
    case notAvailable
}

// MARK: - Pacing Info

/// 配速計算結果
struct PacingInfo {
    /// 配速狀態
    let status: PaceStatus
    /// 配速差值（正=用太快, 負=用太慢）
    let paceDelta: Double
    /// 時間已過比例 (0~1)
    let elapsedRatio: Double
    /// 額度已用比例 (0~1)
    let usageRatio: Double
    /// 預計結束時的使用百分比
    let projectedUsagePercent: Double

    /// 不可用時的預設值
    static let notAvailable = PacingInfo(
        status: .notAvailable,
        paceDelta: 0,
        elapsedRatio: 0,
        usageRatio: 0,
        projectedUsagePercent: 0
    )
}

// MARK: - Pacing Calculator

/// 配速計算器
enum PacingCalculator {

    /// 取得限制類型對應的總週期（秒）
    /// - Parameter type: 限制類型
    /// - Returns: 總週期（秒），extraUsage 無週期概念返回 nil
    static func totalPeriod(for type: LimitType) -> TimeInterval? {
        switch type {
        case .fiveHour:
            return 5 * 3600          // 18000s
        case .sevenDay, .opusWeekly, .sonnetWeekly:
            return 7 * 24 * 3600     // 604800s
        case .extraUsage:
            return nil               // 無週期
        }
    }

    /// 計算配速資訊
    /// - Parameters:
    ///   - type: 限制類型
    ///   - limitData: 限制數據
    ///   - threshold: 配速閾值（0~1），預設 0.15
    ///   - now: 當前時間（方便測試注入）
    /// - Returns: 配速資訊
    static func calculatePacing(
        for type: LimitType,
        limitData: UsageData.LimitData,
        threshold: Double = 0.15,
        now: Date = Date()
    ) -> PacingInfo {
        // 取得總週期
        guard let period = totalPeriod(for: type) else {
            return .notAvailable
        }

        // 需要 resetsAt 才能計算
        guard let resetsAt = limitData.resetsAt else {
            return .notAvailable
        }

        // 計算已過時間
        let timeRemaining = resetsAt.timeIntervalSince(now)

        // 如果週期已到期（timeRemaining <= 0），無法計算
        guard timeRemaining > 0 else {
            return .notAvailable
        }

        let elapsed = period - timeRemaining

        // 如果 elapsed 為負（resetsAt 在未來超過一個週期），無法計算
        guard elapsed >= 0 else {
            return .notAvailable
        }

        let elapsedRatio = elapsed / period
        let usageRatio = limitData.percentage / 100.0

        // 週期剛開始（elapsed < 10% 總時間）時不顯示配速，避免誤判
        guard elapsedRatio >= 0.10 else {
            return PacingInfo(
                status: .notAvailable,
                paceDelta: usageRatio - elapsedRatio,
                elapsedRatio: elapsedRatio,
                usageRatio: usageRatio,
                projectedUsagePercent: elapsedRatio > 0 ? (usageRatio / elapsedRatio) * 100.0 : 0
            )
        }

        let paceDelta = usageRatio - elapsedRatio

        // 預計結束時的使用百分比
        let projectedUsagePercent = (usageRatio / elapsedRatio) * 100.0

        // 判斷配速狀態
        let status: PaceStatus
        if paceDelta > threshold {
            status = .overPacing
        } else if paceDelta < -threshold {
            status = .underPacing
        } else {
            status = .onTrack
        }

        return PacingInfo(
            status: status,
            paceDelta: paceDelta,
            elapsedRatio: elapsedRatio,
            usageRatio: usageRatio,
            projectedUsagePercent: projectedUsagePercent
        )
    }

    /// 計算所有活躍限制中最嚴重的配速狀態
    /// - Parameters:
    ///   - data: 用量數據
    ///   - threshold: 配速閾值（0~1）
    /// - Returns: 最嚴重的配速狀態
    static func overallPacingStatus(
        data: UsageData,
        threshold: Double = 0.15
    ) -> PaceStatus {
        var worstStatus: PaceStatus = .notAvailable

        let checks: [(LimitType, UsageData.LimitData?)] = [
            (.fiveHour, data.fiveHour),
            (.sevenDay, data.sevenDay),
            (.opusWeekly, data.opus),
            (.sonnetWeekly, data.sonnet)
        ]

        for (type, limitData) in checks {
            guard let limitData = limitData else { continue }
            let info = calculatePacing(for: type, limitData: limitData, threshold: threshold)

            switch info.status {
            case .overPacing:
                return .overPacing  // 最嚴重，直接返回
            case .underPacing:
                worstStatus = .underPacing
            case .onTrack:
                if worstStatus == .notAvailable {
                    worstStatus = .onTrack
                }
            case .notAvailable:
                break
            }
        }

        return worstStatus
    }
}
