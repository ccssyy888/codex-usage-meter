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
