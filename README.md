<h1 align="center">Codex Usage Meter</h1>

<p align="center">在 macOS 菜单栏查看 Codex 剩余额度和本地任务状态。</p>

<h2 align="center"><a href="https://ccssyy888.github.io/codex-usage-meter/">访问官网与下载 →</a></h2>

<p align="center">
  <a href="https://github.com/ccssyy888/codex-usage-meter/releases/download/v0.3.1/Codex-Usage-Meter-v0.3.1-macOS.zip">直接下载 v0.3.1</a> ·
  <a href="https://github.com/ccssyy888/codex-usage-meter/releases/tag/v0.3.1">版本说明</a> ·
  <a href="https://github.com/ccssyy888/codex-usage-meter/releases/download/v0.3.1/Codex-Usage-Meter-v0.3.1-macOS.zip.sha256">校验文件</a> ·
  <a href="README.en.md">English</a>
</p>

<p align="center"><sub>macOS 14+ · Apple Silicon / Intel · 免费开源</sub></p>

<p align="center">
  <a href="https://ccssyy888.github.io/codex-usage-meter/">
    <img src="website/assets/product.jpg" width="900" alt="Mac 菜单栏显示 72，展开 Pro 面板可见本周剩余 72% 和 2 次可用重置">
  </a>
</p>
<p align="center"><sub>桌面示意图，面板使用模拟数据。</sub></p>

**v0.3.1** 修复了登录状态过期后额度一直显示横杠的问题。应用会重新连接本机 Codex，并在额度重置时自动查询。手动刷新暂不可用时，面板会显示等待时间。

## 菜单栏里的数字代表什么

**菜单栏按 Codex 实际返回的额度周期显示。** 点击菜单栏数字，查看各周期的剩余百分比、倒计时和下次刷新时间。

| 账户示例 | 菜单栏 | 展开面板 |
| --- | --- | --- |
| Pro 仅有周额度 | 本周剩余百分比 | 只显示本周额度 |
| Plus 同时有两种额度 | 5 小时剩余百分比 | 同时显示 5 小时和本周额度 |

<p align="center">
  <img src="docs/images/overview-pro-zh-cn-v0.3.1.png" width="320" alt="Pro 示例，本周剩余 72%，可重置 2 次">
  <img src="docs/images/overview-plus-zh-cn-v0.3.1.png" width="320" alt="Plus 示例，5 小时剩余 84%，本周剩余 46%，可重置 2 次">
</p>

## 查看重置次数和任务状态

- **额度重置**　后台查询可用次数，展开面板时按需获取每次重置的到期时间。明细不全时保留已知次数和有效日期，面板打开期间自动补查。应用不会使用重置。
- **自动刷新**　本机有任务运行时每 3 分钟查询一次，空闲时每 15 分钟一次。合并任务结束后的刷新请求，包括两次检查之间完成的短任务。打开面板时，若数据已超过 2 分钟，也会刷新。请求失败后逐步延长重试间隔。
- **本地任务**　任务执行或等待工具返回时，图标上方会出现颗粒动画。所有本地任务结束或中断后，动画停止。它不计量 Token，也不显示其他设备上的任务。
- **系统集成**　支持简体中文和英文，遵循 macOS「减少动态效果」设置，不显示 Dock 图标。

<details>
<summary>查看深浅色菜单栏的任务动画</summary>

<p align="center">
  <img src="docs/images/activity-zh-cn-v0.3.0.gif" width="600" alt="本地任务运行时，菜单栏图标上方出现颗粒动画">
</p>

</details>

## 安装

需要 macOS 14 或以上版本，以及已登录的 Codex。应用优先使用你选择的路径或独立安装的 CLI，也能在「应用程序」中查找 ChatGPT 或 Codex 桌面端内置的 CLI。

1. 下载上方的 macOS ZIP。
2. 若正在使用旧版，请先从菜单栏退出。解压后将 **Codex Usage Meter.app** 拖入「应用程序」，升级时替换旧版。
3. 打开应用。若未找到 Codex，在菜单栏面板中手动选择 `codex` 可执行文件。

安装包尚未经过 Apple 公证。如果系统阻止打开，请先确认文件来自本仓库且你信任它，再到 **系统设置 → 隐私与安全性 → 安全性** 选择 **仍要打开**。详见 [Apple 说明](https://support.apple.com/zh-cn/guide/mac-help/mh40616/mac)。

将 ZIP 和校验文件放在同一目录，在该目录运行以下命令检查下载是否完整。

```bash
shasum -a 256 -c Codex-Usage-Meter-v0.3.1-macOS.zip.sha256
```

## 数据与隐私

额度通过本机 Codex app-server 获取，应用会禁用该进程的 `remote_control`，不会读取或保存 `~/.codex/auth.json`。重置明细仅在内存中缓存，最长 1 小时。若同一账户暂时没有返回次数，面板会标注上次获取时间。明确返回 0 次或切换账户时清除旧明细。

任务动画读取运行中 Codex 进程持有的会话文件，解析任务开始、完成和中断事件，不遍历历史会话目录。会话内容在解析时会短暂经过内存，不保存到磁盘，也不上传。

无广告、无统计。应用只持久保存你选择的 Codex 路径。文件读取方式及数据处理细节见 [PRIVACY.md](PRIVACY.md)。

## 从源码运行

需要 Xcode 16 或 Swift 6.0 以上版本。

```bash
swift run --disable-sandbox CodexMeterCoreTests
./scripts/build_app.sh
```

构建结果在 `outputs/Codex Usage Meter.app`。以下命令使用模拟数据预览任务动画。

```bash
open -n "outputs/Codex Usage Meter.app" --args --demo --demo-activity
```

本次已核对独立 CLI `0.154.0` 和桌面端内置 CLI `0.180.0-alpha.5.1` 的额度响应。Codex 协议更新后可能需要适配。

## 反馈

问题和建议请提交到 [Issues](https://github.com/ccssyy888/codex-usage-meter/issues)。报告问题时，请附上 macOS 和 Codex CLI 版本。维护者发布流程见 [RELEASING.md](RELEASING.md)。

## 许可

[MIT](LICENSE) © 2026 ccssyy888

独立的非官方项目，与 OpenAI 无关联，也未获其背书。“OpenAI”和“Codex”是其各自权利人的商标。
