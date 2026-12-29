import Foundation

public struct RateLimitWindow: Codable, Equatable, Sendable {
    public let usedPercent: Double
    public let windowDurationMins: Int?
    public let resetsAt: Date?

    public init(usedPercent: Double, windowDurationMins: Int?, resetsAt: Date?) {
        self.usedPercent = usedPercent
        self.windowDurationMins = windowDurationMins
        self.resetsAt = resetsAt
    }

    public var remainingPercent: Int {
        min(100, max(0, Int((100 - usedPercent).rounded())))
    }

    public var title: String {
        switch windowDurationMins {
        case 300: return MeterLocalization.text("quota.five_hour", fallback: "5 小时")
        case 10_080: return MeterLocalization.text("quota.weekly", fallback: "本周")
        case let minutes? where minutes > 0 && minutes % 1_440 == 0:
            return MeterLocalization.format("quota.days", fallback: "%d 天", minutes / 1_440)
        case let minutes? where minutes > 0 && minutes % 60 == 0:
            return MeterLocalization.format("quota.hours", fallback: "%d 小时", minutes / 60)
        case let minutes? where minutes > 0:
            return MeterLocalization.format("quota.minutes", fallback: "%d 分钟", minutes)
        default: return MeterLocalization.text("quota.generic", fallback: "额度")
        }
    }
}

public struct CreditsBalance: Codable, Equatable, Sendable {
    public let hasCredits: Bool
    public let unlimited: Bool
    public let balance: String?

    public init(hasCredits: Bool, unlimited: Bool, balance: String?) {
        self.hasCredits = hasCredits
        self.unlimited = unlimited
        self.balance = balance
    }
}

public struct RateLimitSnapshot: Codable, Equatable, Sendable {
    public let limitID: String?
    public let primary: RateLimitWindow?
    public let secondary: RateLimitWindow?
    public let credits: CreditsBalance?
    public let planType: String?
    public let reachedType: String?
    public let fetchedAt: Date

    public init(
        limitID: String?,
        primary: RateLimitWindow?,
        secondary: RateLimitWindow?,
        credits: CreditsBalance?,
        planType: String?,
        reachedType: String?,
        fetchedAt: Date
    ) {
        self.limitID = limitID
        self.primary = primary
        self.secondary = secondary
        self.credits = credits
        self.planType = planType
        self.reachedType = reachedType
        self.fetchedAt = fetchedAt
    }

    // A weekly-only account can have a 10,080-minute primary and no secondary.
    public var displayWindows: [RateLimitWindow] {
        let windows = [primary, secondary].compactMap { $0 }
        if windows.count == 2, let duration = windows[1].windowDurationMins {
            if duration == windows[0].windowDurationMins { return [windows[0]] }
            if duration == 300 { return windows.reversed() }
        }
        return windows
    }

    public var planTitle: String? {
        switch planType?.lowercased() {
        case "pro", "prolite", "promax": return "Pro"
        case "plus": return "Plus"
        case "free": return "Free"
        case "go": return "Go"
        case "team", "business": return "Business"
        case "enterprise": return "Enterprise"
        case "edu": return "Edu"
        default: return nil
        }
    }

    public func merging(_ update: RateLimitSnapshot) -> RateLimitSnapshot {
        // A rolling update can move a window to the other slot. Don't retain
        // the older copy in that case, but keep genuinely omitted windows.
        var first = update.primary ?? primary
        var second = update.secondary ?? secondary
        if let duration = first?.windowDurationMins, second?.windowDurationMins == duration {
            if update.primary == nil { first = nil } else { second = nil }
        }
        return RateLimitSnapshot(
            limitID: update.limitID ?? limitID,
            primary: first,
            secondary: second,
            credits: update.credits ?? credits,
            planType: update.planType ?? planType,
            reachedType: update.reachedType ?? reachedType,
            fetchedAt: update.hasQuotaWindowUpdate ? update.fetchedAt : fetchedAt
        )
    }

    public var hasQuotaWindowUpdate: Bool {
        primary != nil || secondary != nil
    }

    public var isMainCodexLimit: Bool {
        limitID == "codex"
    }
}

public struct ResetCredit: Codable, Equatable, Sendable {
    public let id: String
    public let title: String?
    public let description: String?
    public let expiresAt: Date?

    public init(id: String, title: String?, description: String?, expiresAt: Date?) {
        self.id = id
        self.title = title
        self.description = description
        self.expiresAt = expiresAt
    }
}

public struct ResetCreditsSnapshot: Codable, Equatable, Sendable {
    public let availableCount: Int
    public let credits: [ResetCredit]?

    public init(availableCount: Int, credits: [ResetCredit]?) {
        self.availableCount = max(0, availableCount)
        self.credits = credits
    }

    public var creditsForDisplay: [ResetCredit?] {
        guard availableCount > 0 else { return [] }
        let knownCredits = Array(
            (credits ?? [])
                .sorted(by: Self.expiresSooner)
                .prefix(availableCount)
        )
        let missingCount = availableCount - knownCredits.count
        return knownCredits.map(Optional.some) + Array(repeating: nil, count: missingCount)
    }

    private static func expiresSooner(_ lhs: ResetCredit, _ rhs: ResetCredit) -> Bool {
        switch (lhs.expiresAt, rhs.expiresAt) {
        case let (left?, right?):
            if left == right { return lhs.id < rhs.id }
            return left < right
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            return lhs.id < rhs.id
        }
    }
}

private struct RateLimitWindowPayload: Decodable {
    let usedPercent: Double?
    let windowDurationMins: Int?
    let resetsAt: TimeInterval?

    var value: RateLimitWindow? {
        guard let usedPercent else { return nil }
        return RateLimitWindow(
            usedPercent: usedPercent,
            windowDurationMins: windowDurationMins,
            resetsAt: resetsAt.map(Date.init(timeIntervalSince1970:))
        )
    }
}

private struct CreditsPayload: Decodable {
    let hasCredits: Bool?
    let unlimited: Bool?
    let balance: String?

    var value: CreditsBalance? {
        guard hasCredits != nil || unlimited != nil || balance != nil else { return nil }
        return CreditsBalance(
            hasCredits: hasCredits ?? false,
            unlimited: unlimited ?? false,
            balance: balance
        )
    }
}

private struct RateLimitPayload: Decodable {
    let limitId: String?
    let primary: RateLimitWindowPayload?
    let secondary: RateLimitWindowPayload?
    let credits: CreditsPayload?
    let planType: String?
    let rateLimitReachedType: String?

    func value(now: Date) -> RateLimitSnapshot {
        RateLimitSnapshot(
            limitID: limitId,
            primary: primary?.value,
            secondary: secondary?.value,
            credits: credits?.value,
            planType: planType,
            reachedType: rateLimitReachedType,
            fetchedAt: now
        )
    }
}

private struct ResetCreditPayload: Decodable {
    let id: String
    let title: String?
    let description: String?
    let expiresAt: TimeInterval?

    var value: ResetCredit {
        ResetCredit(
            id: id,
            title: title,
            description: description,
            expiresAt: expiresAt.map(Date.init(timeIntervalSince1970:))
        )
    }
}

private struct ResetCreditsPayload: Decodable {
    let availableCount: Int
    let credits: [ResetCreditPayload]?

    private enum CodingKeys: CodingKey { case availableCount, credits }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        availableCount = try container.decode(Int.self, forKey: .availableCount)
        // A malformed detail must not hide the count or the remaining rows.
        guard var rows = try? container.nestedUnkeyedContainer(forKey: .credits) else {
            credits = nil
            return
        }
        var valid: [ResetCreditPayload] = []
        while !rows.isAtEnd {
            let row = try rows.superDecoder()
            if let credit = try? ResetCreditPayload(from: row) { valid.append(credit) }
        }
        credits = valid.isEmpty && rows.currentIndex > 0 ? nil : valid
    }

    var value: ResetCreditsSnapshot {
        ResetCreditsSnapshot(
            availableCount: availableCount,
            credits: credits?.map(\.value)
        )
    }
}

private struct ReadResultPayload: Decodable {
    let accountId: String?
    let rateLimits: RateLimitPayload?
    let rateLimitsByLimitId: [String: RateLimitPayload]?
    let rateLimitResetCredits: ResetCreditsPayload?
}

private struct UpdateParamsPayload: Decodable {
    let rateLimits: RateLimitPayload
}

public enum RateLimitsParsingError: LocalizedError {
    case missingMainLimit

    public var errorDescription: String? {
        switch self {
        case .missingMainLimit:
            return MeterLocalization.text(
                "error.missing_main_limit",
                fallback: "Codex 返回的数据中没有主额度信息。"
            )
        }
    }
}

public enum RateLimitsResponseParser {
    public static func parseReadResult(
        _ data: Data,
        now: Date = Date()
    ) throws -> (snapshot: RateLimitSnapshot, resetCredits: ResetCreditsSnapshot?, accountID: String?) {
        let result = try JSONDecoder().decode(ReadResultPayload.self, from: data)
        guard let main = preferredMainLimit(result, now: now) else { throw RateLimitsParsingError.missingMainLimit }
        return (main, result.rateLimitResetCredits?.value, result.accountId)
    }

    public static func parseUpdateParams(
        _ data: Data,
        now: Date = Date()
    ) throws -> RateLimitSnapshot {
        let update = try JSONDecoder().decode(UpdateParamsPayload.self, from: data)
        return update.rateLimits.value(now: now)
    }

    private static func preferredMainLimit(_ result: ReadResultPayload, now: Date) -> RateLimitSnapshot? {
        func main(_ payload: RateLimitPayload?) -> RateLimitSnapshot? {
            guard let payload, payload.limitId == nil || payload.limitId == "codex" else { return nil }
            return payload.value(now: now)
        }
        let direct = main(result.rateLimits)
        if let direct, direct.hasQuotaWindowUpdate { return direct }
        // Only fill an empty primary response from the same request's Codex bucket.
        // Never resurrect a second window omitted by a valid weekly-only response.
        guard let fallback = main(result.rateLimitsByLimitId?["codex"]) else { return direct }
        return direct?.merging(fallback) ?? fallback
    }
}
