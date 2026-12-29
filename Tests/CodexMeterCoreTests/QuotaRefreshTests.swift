import CodexMeterCore
import Foundation

func runQuotaRefreshTests() {
    func time(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }
    let credit = ResetCredit(id: "reset", title: nil, description: nil, expiresAt: time(7_200))
    let full = ResetCreditsSnapshot(availableCount: 1, credits: [credit])
    let summary = ResetCreditsSnapshot(availableCount: 1, credits: nil)

    check("后台只更新次数，明细缓存一小时，未返回次数时显示上次获取时间") {
        var cache = ResetCreditCache()
        cache.update(full, accountID: "A", at: time(0))
        cache.update(summary, accountID: "A", at: time(180))
        expect(cache.value == full && !cache.needsDetails, "后台刷新不应清空明细")
        cache.update(nil, accountID: "A", at: time(300))
        expect(cache.value == full && cache.cachedCountDate == time(180), "暂缺时保留上次值及其时间")
        cache.update(summary, accountID: "A", at: time(3_599))
        expect(cache.value == full && cache.cachedCountDate == nil, "新次数应解除过期提示")
        cache.expire(at: time(3_600))
        expect(cache.value == summary && cache.needsDetails, "重新读取次数不能延长明细缓存")
        cache.update(nil, accountID: "A", at: time(3_601))
        cache.expire(at: time(7_199))
        expect(cache.value == nil, "不可无限期展示上次的次数")
    }

    check("切换账户、到期、总数变化、明确归零都不能带入旧明细") {
        var cache = ResetCreditCache()
        cache.update(full, accountID: "A", at: time(4_000))
        cache.update(summary, accountID: "B", at: time(4_010))
        expect(cache.value == summary, "其他账户的到期日期不可见")
        cache.update(full, accountID: "A", at: time(4_050))
        cache.update(nil, accountID: nil, at: time(4_060))
        expect(cache.value == nil, "无法确认账户时不得复用旧次数")
        cache.update(full, accountID: "A", at: time(4_100))
        cache.update(ResetCreditsSnapshot(availableCount: 2, credits: nil), accountID: "A", at: time(4_200))
        expect(cache.value?.credits == nil && cache.needsDetails, "不能臆测变化后的明细")
        cache.update(full, accountID: "A", at: time(4_300))
        cache.expire(at: time(7_200))
        expect(cache.value?.credits == nil, "过期日期不能继续展示为可用")
        cache.update(ResetCreditsSnapshot(availableCount: 0, credits: []), accountID: "A", at: time(7_201))
        expect(cache.value?.availableCount == 0 && !cache.needsDetails, "明确归零后无需请求明细")
    }

    check("缺行、空明细和未知到期时间按需补查，保留有效明细并遵守缓存期限") {
        var cache = ResetCreditCache()
        var policy = QuotaRefreshPolicy()
        let partial = try RateLimitsResponseParser.parseReadResult(Data("""
        {"rateLimits":{"limitId":"codex"},"rateLimitResetCredits":{"availableCount":2,
         "credits":[{"id":"bad","expiresAt":"unknown"},{"id":"reset","expiresAt":7200}]}}
        """.utf8)).resetCredits
        func poll(_ seconds: Double, open: Bool = true) -> QuotaRefreshPolicy.Read? {
            policy.begin(at: time(seconds), active: false, panelVisible: open, needsDetails: cache.needsDetails)
        }
        expect(poll(0) == .details, "面板首次请求明细")
        cache.update(partial, accountID: "A", at: time(1))
        expect(cache.value?.credits == [credit] && cache.needsDetails, "损坏的行不应遮挡其余明细")
        policy.succeeded(at: time(1), needsDetails: cache.needsDetails)
        cache.update(ResetCreditsSnapshot(availableCount: 2, credits: []), accountID: "A", at: time(2))
        expect(cache.value?.credits == [credit] && cache.needsDetails, "空列表不能清掉同一账户的已有明细")
        expect(poll(30) == nil && poll(31, open: false) == nil && poll(32) == .details, "仅面板可见且退避到期才补查")
        cache.expire(at: time(3601))
        expect(cache.value?.credits == nil, "空列表不能延长不完整明细的缓存寿命")
        cache.update(ResetCreditsSnapshot(availableCount: 1, credits: []), accountID: "A", at: time(3602))
        expect(cache.needsDetails, "空明细仍需补查")
        let unknown = ResetCredit(id: "unknown", title: nil, description: nil, expiresAt: nil)
        cache.update(ResetCreditsSnapshot(availableCount: 1, credits: [unknown]), accountID: "A", at: time(3603))
        expect(cache.needsDetails, "到期时间未知仍需补查")
        cache.update(full, accountID: "A", at: time(3604))
        policy.succeeded(at: time(3604), needsDetails: cache.needsDetails)
        expect(!cache.needsDetails && poll(3605) == nil, "明细齐全应停止补查")
    }

    check("活跃 3 分钟、空闲 15 分钟、面板 2 分钟，各类触发共享一次请求") {
        var policy = QuotaRefreshPolicy()
        func poll(_ seconds: Double, active: Bool = false, open: Bool = false) -> QuotaRefreshPolicy.Read? {
            policy.begin(at: time(seconds), active: active, panelVisible: open,
                         needsDetails: false, trigger: open ? .openPanel : .timer)
        }
        expect(poll(0) == .summary, "首次应读取摘要")
        expect(poll(1, open: true) == nil, "有在途请求时打开面板不并发查询")
        policy.succeeded(at: time(1), needsDetails: false)
        expect(poll(180, active: true) == nil && poll(181, active: true) == .summary, "活跃间隔错误")
        policy.succeeded(at: time(182), needsDetails: false)
        expect(poll(1_081) == nil && poll(1_082) == .summary, "空闲间隔错误")
        policy.succeeded(at: time(1_084), needsDetails: false)
        expect(poll(1_203, open: true) == nil && poll(1_204, open: true) == .summary, "开面板间隔错误")
        policy.succeeded(at: time(1_205), needsDetails: false)
        policy.taskEnded(at: time(1_245))
        policy.taskEnded(at: time(1_247))
        expect(poll(1_250) == nil && poll(1_252) == .summary, "相邻任务应合并为一次结束刷新")
    }

    check("跨重置点的旧响应只补查一次，多个周期、唤醒与限流共享调度") {
        var policy = QuotaRefreshPolicy()
        func poll(_ t: Double, panel: Bool = false) -> QuotaRefreshPolicy.Read? {
            policy.begin(at: time(t), active: false, panelVisible: panel, needsDetails: panel,
                         trigger: panel ? .resume : .timer, resetDates: [time(60), time(90), time(95)])
        }
        expect(poll(59) == .summary && poll(60) == nil, "在途请求不可重复发起")
        policy.succeeded(at: time(61), needsDetails: false)
        expect(poll(61) == .summary, "请求早于重置时应立即补查")
        policy.succeeded(at: time(62), needsDetails: false)
        expect(poll(63) == nil && poll(89) == nil, "服务端返回相同重置时间不能反复补查")
        expect(poll(90) == .summary, "恰好到期的另一个周期应触发刷新")
        policy.failed(at: time(91), throttled: true)
        expect(poll(95, panel: true) == nil, "重置不可绕开限流")
        expect(poll(391, panel: true) == .details, "限流结束后合并查询明细和所有过期周期")
        policy.succeeded(at: time(392), needsDetails: false)
        expect(poll(393) == nil, "补查后不应重复请求")
    }

    check("手动按钮的在途、冷却、失败和限流提示与实际可重试时刻一致") {
        var policy = QuotaRefreshPolicy()
        func tap(_ t: Double) -> QuotaRefreshPolicy.Read? {
            policy.begin(at: time(t), active: false, panelVisible: true, needsDetails: false, trigger: .manual)
        }
        expect(tap(0) == .summary && policy.manualState(at: time(1)) == .refreshing, "在途时应显示刷新中")
        policy.succeeded(at: time(2), needsDetails: false)
        expect(policy.manualState(at: time(6.1)) == .cooldown(1) && tap(6.1) == nil, "冷却倒计时需向上取整")
        expect(policy.manualState(at: time(7)) == .ready && tap(7) == .summary, "5 秒后应允许手动刷新")
        policy.failed(at: time(8), throttled: false)
        expect(policy.manualState(at: time(9)) == .retry(29, throttled: false) && tap(9) == nil, "普通退避时间不一致")
        expect(tap(38) == .summary, "普通退避结束可查询")
        policy.failed(at: time(40), throttled: true)
        expect(policy.manualState(at: time(43)) == .retry(297, throttled: true), "限流提示不一致")
        expect(tap(339.9) == nil && policy.manualState(at: time(340)) == .ready && tap(340) == .summary,
               "限流结束时应恢复按钮")
    }

    check("按需加载到期时间，超时退避且限流期间不允许重复手动请求") {
        var policy = QuotaRefreshPolicy()
        func poll(_ seconds: Double, visible: Bool, manual: Bool = false) -> QuotaRefreshPolicy.Read? {
            policy.begin(at: time(seconds), active: false, panelVisible: visible,
                         needsDetails: true, trigger: manual ? .manual : .timer)
        }
        expect(poll(0, visible: false) == .summary, "后台不加载明细")
        policy.succeeded(at: time(2), needsDetails: true)
        expect(poll(4, visible: true) == .details, "有次数无到期信息时打开面板加载一次")
        expect(poll(5, visible: true, manual: true) == nil, "重复刷新应合并")
        policy.succeeded(at: time(9), needsDetails: true)
        expect(poll(10, visible: true) == nil && poll(39, visible: false) == nil, "未到期或已关闭面板不重试")
        expect(poll(40, visible: true) == .details, "退避结束且可见时允许重试")
        policy.failed(at: time(41), throttled: true)
        expect(poll(340, visible: true, manual: true) == nil, "限流退避不能被手动刷新绕开")
        expect(poll(341, visible: false) == .summary, "退避后重新读取摘要")
    }
}
