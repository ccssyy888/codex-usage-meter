import Foundation

/// Session-only cache. A summary read can confirm the count without fetching
/// the individual expiries. Neither an account identifier nor rows go to disk.
public struct ResetCreditCache {
    private static let lifetime: TimeInterval = 3_600
    private var accountID: String?
    private var countDate: Date?
    private var detailsDate: Date?
    public private(set) var value: ResetCreditsSnapshot?
    public private(set) var cachedCountDate: Date?

    public init() {}

    public var needsDetails: Bool {
        guard let value, cachedCountDate == nil else { return true }
        guard value.availableCount > 0 else { return false }
        guard let rows = value.credits else { return true }
        return rows.count < value.availableCount || rows.contains { $0.expiresAt == nil }
    }

    public mutating func update(_ summary: ResetCreditsSnapshot?, accountID: String?, at now: Date) {
        if accountID != self.accountID || (accountID ?? "").isEmpty {
            self = Self()
            self.accountID = accountID
        }
        expire(at: now)
        guard let summary else {
            cachedCountDate = countDate
            return
        }
        countDate = now
        cachedCountDate = nil
        if summary.availableCount == 0 || summary.availableCount != value?.availableCount || summary.credits?.isEmpty == false {
            detailsDate = summary.credits == nil ? nil : now
            value = summary
        }
        expire(at: now)
    }

    public mutating func expire(at now: Date) {
        guard let value else { return }
        let expired = value.credits?.contains { ($0.expiresAt ?? .distantFuture) <= now } == true
        if let cachedCountDate, expired || now.timeIntervalSince(cachedCountDate) >= Self.lifetime {
            self = Self()
        } else if let detailsDate, expired || now.timeIntervalSince(detailsDate) >= Self.lifetime {
            self.detailsDate = nil
            self.value = ResetCreditsSnapshot(availableCount: value.availableCount, credits: nil)
        }
    }
}

/// All refresh triggers share one in-flight request and retry deadline.
public struct QuotaRefreshPolicy {
    public enum Read { case summary, details }
    public enum Trigger { case timer, openPanel, manual, resume }
    public enum ManualState: Equatable {
        case ready
        case refreshing
        case cooldown(Int)
        case retry(Int, throttled: Bool)
    }

    private var lastRead: Date?
    private var lastRequestAt: Date?
    private var completionDue: Date?
    private var failures = 0
    private var throttled = false
    private var detailFailures = 0
    private var detailRetryAt: Date?
    public private(set) var retryAt: Date?
    public private(set) var pending: Read?

    public init() {}

    public static func interval(active: Bool) -> TimeInterval { active ? 180 : 900 }

    public func manualState(at now: Date) -> ManualState {
        if pending != nil { return .refreshing }
        if let retryAt, retryAt > now {
            return .retry(Int(ceil(retryAt.timeIntervalSince(now))), throttled: throttled)
        }
        if let lastRead {
            let remaining = lastRead.addingTimeInterval(5).timeIntervalSince(now)
            if remaining > 0 { return .cooldown(Int(ceil(remaining))) }
        }
        return .ready
    }

    public mutating func taskEnded(at now: Date) {
        completionDue = now.addingTimeInterval(5)
    }

    public mutating func begin(
        at now: Date, active: Bool, panelVisible: Bool, needsDetails: Bool,
        trigger: Trigger = .timer, resetDates: [Date] = []
    ) -> Read? {
        guard pending == nil, now >= (retryAt ?? .distantPast) else { return nil }
        if trigger == .manual, manualState(at: now) != .ready { return nil }
        let age = lastRead.map { now.timeIntervalSince($0) } ?? .infinity
        let details = panelVisible && needsDetails && now >= (detailRetryAt ?? .distantPast)
        let opened = trigger == .openPanel || trigger == .resume
        let completion = !active && now >= (completionDue ?? .distantFuture) && age >= 30
        // A request started before a reset can still return the old percentage
        // after the boundary. Cover every elapsed window with one new read.
        let resetDue = resetDates.contains { $0 <= now && $0 > (lastRequestAt ?? .distantPast) }
        let due = retryAt != nil || resetDue || age >= Self.interval(active: active)
            || completion || (opened && age >= 120) || trigger == .manual
        guard details || due else { return nil }
        lastRequestAt = now
        pending = details ? .details : .summary
        completionDue = nil
        return pending
    }

    public mutating func succeeded(at now: Date, needsDetails: Bool) {
        lastRead = now
        failures = 0
        throttled = false
        retryAt = nil
        if !needsDetails {
            detailFailures = 0
            detailRetryAt = nil
        } else if pending == .details {
            // Codex may return a usable summary even when its detail request timed out.
            detailRetryAt = now.addingTimeInterval(ReconnectPolicy.delay(forAttempt: detailFailures))
            detailFailures += 1
        }
        pending = nil
    }

    public mutating func failed(at now: Date, throttled: Bool) {
        pending = nil
        self.throttled = throttled
        let delay = max(throttled ? 300 : 0, ReconnectPolicy.delay(forAttempt: failures))
        retryAt = now.addingTimeInterval(delay)
        failures += 1
    }
}
