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
        return value.availableCount > 0 && detailsDate == nil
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
        if summary.availableCount == 0 || summary.availableCount != value?.availableCount || summary.credits != nil {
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

    private var lastRead: Date?
    private var completionDue: Date?
    private var failures = 0
    private var detailFailures = 0
    private var detailRetryAt: Date?
    public private(set) var retryAt: Date?
    public private(set) var pending: Read?

    public init() {}

    public static func interval(active: Bool) -> TimeInterval { active ? 180 : 900 }

    public mutating func taskEnded(at now: Date) {
        completionDue = now.addingTimeInterval(5)
    }

    public mutating func begin(
        at now: Date, active: Bool, panelVisible: Bool, needsDetails: Bool,
        trigger: Trigger = .timer
    ) -> Read? {
        guard pending == nil, now >= (retryAt ?? .distantPast) else { return nil }
        let age = lastRead.map { now.timeIntervalSince($0) } ?? .infinity
        let details = panelVisible && needsDetails && now >= (detailRetryAt ?? .distantPast)
        let opened = trigger == .openPanel || trigger == .resume
        let completion = !active && now >= (completionDue ?? .distantFuture) && age >= 30
        let due = retryAt != nil || age >= Self.interval(active: active)
            || completion || (opened && age >= 120) || (trigger == .manual && age >= 5)
        guard details || due else { return nil }
        pending = details ? .details : .summary
        completionDue = nil
        return pending
    }

    public mutating func succeeded(at now: Date, needsDetails: Bool) {
        lastRead = now
        failures = 0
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
        let delay = max(throttled ? 300 : 0, ReconnectPolicy.delay(forAttempt: failures))
        retryAt = now.addingTimeInterval(delay)
        failures += 1
    }
}
