<h1 align="center">Codex Usage Meter</h1>

<p align="center">View Codex quota and local task activity in the macOS menu bar.</p>

<h2 align="center"><a href="https://ccssyy888.github.io/codex-usage-meter/">Visit the website →</a></h2>

<p align="center">
  <a href="https://github.com/ccssyy888/codex-usage-meter/releases/download/v0.3.1/Codex-Usage-Meter-v0.3.1-macOS.zip">Download v0.3.1</a> ·
  <a href="https://github.com/ccssyy888/codex-usage-meter/releases/tag/v0.3.1">Release notes</a> ·
  <a href="https://github.com/ccssyy888/codex-usage-meter/releases/download/v0.3.1/Codex-Usage-Meter-v0.3.1-macOS.zip.sha256">Checksum</a> ·
  <a href="README.md">简体中文</a>
</p>

<p align="center"><sub>macOS 14+ · Apple Silicon / Intel · Free and open source</sub></p>

<p align="center">
  <a href="https://ccssyy888.github.io/codex-usage-meter/">
    <img src="docs/images/desktop-en-v0.3.0.jpg" width="900" alt="Mac menu bar showing 72, with the Pro panel open to show 72% remaining this week and two reset credits">
  </a>
</p>
<p align="center"><sub>Desktop illustration with sample data.</sub></p>

**v0.3.1** fixes a persistent dash after the local Codex sign-in expires. The app reconnects automatically, checks quota at reset time, and shows a countdown when manual refresh is temporarily unavailable.

## What the menu bar number means

**The menu bar follows the quota windows Codex reports for your account.** Click the number to see the remaining percentage, countdown, and next reset time for each window.

| Example account | Menu bar | Open panel |
| --- | --- | --- |
| Pro with a weekly limit | Weekly percentage remaining | Weekly quota only |
| Plus with both limits | Five-hour percentage remaining | Five-hour and weekly quotas |

<p align="center">
  <img src="docs/images/overview-pro-en-v0.3.1.png" width="320" alt="Pro example with 72% remaining this week and two reset credits">
  <img src="docs/images/overview-plus-en-v0.3.1.png" width="320" alt="Plus example with 84% left for five hours, 46% for the week, and two reset credits">
</p>

## Reset credits and task activity

- **Reset credits.** Background checks fetch the count. Opening the panel fetches expiry dates as needed. The panel keeps the count and valid dates visible while it retries missing details. The app never redeems credits.
- **Automatic refresh.** The app checks every 3 minutes during local tasks and every 15 minutes when idle. It groups task completions, including short tasks in tracked sessions, and refreshes data at least 2 minutes old when you open the panel. Failed requests retry at increasing intervals.
- **Local activity.** Particles appear above the icon while tasks run or wait for tools. They stop when all local tasks finish or are interrupted. The animation does not measure token usage or show tasks running on other devices.
- **macOS integration.** The app supports English and Simplified Chinese, respects Reduce Motion, and stays out of the Dock.

<details>
<summary>View the animation on light and dark menu bars</summary>

<p align="center">
  <img src="docs/images/activity-en-v0.3.0.gif" width="600" alt="Particles above the menu bar icon while a local task runs">
</p>

</details>

## Installation

Requires macOS 14 or later and a signed-in Codex installation. The app checks your selected path and standalone CLI installations first, then looks for the CLI bundled with ChatGPT or Codex in Applications.

1. Download the macOS ZIP linked above.
2. If upgrading, quit the old version from the menu bar. Unzip the download and move **Codex Usage Meter.app** to Applications, replacing the previous copy.
3. Open the app. If Codex is not found, select the `codex` executable in the menu bar panel.

The app is not notarized. If macOS blocks it, confirm that the download came from this repository and that you trust it, then choose **Open Anyway** in **System Settings → Privacy & Security → Security**. See [Apple's instructions](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac).

Place the ZIP and checksum file in the same folder and run this command from that folder to verify the download.

```bash
shasum -a 256 -c Codex-Usage-Meter-v0.3.1-macOS.zip.sha256
```

## Data and privacy

Quota comes from a local Codex app-server process with `remote_control` disabled. The app does not read or store `~/.codex/auth.json`.

Reset details stay in memory for up to one hour. If a read for the same account omits the count, the panel labels the last known count with its timestamp. An explicit zero or account change clears old details.

For task animation, it reads session files held by running Codex processes and parses task start, completion, and interruption events. It does not scan historical session directories. Session content passes through memory during parsing but is not saved to disk or uploaded.

No ads or analytics. The only persisted setting is the Codex executable path you select. See [PRIVACY.md](PRIVACY.md) for file-access and data-handling details.

## Build from source

Use Xcode 16 or Swift 6.0 or later.

```bash
swift run --disable-sandbox CodexMeterCoreTests
./scripts/build_app.sh
```

The app is created at `outputs/Codex Usage Meter.app`. Run the following command to preview task activity with sample data.

```bash
open -n "outputs/Codex Usage Meter.app" --args --demo --demo-activity
```

Quota responses were checked with the standalone CLI `0.154.0` and the desktop app's bundled CLI `0.180.0-alpha.5.1`. Codex protocol changes may require updates.

## Feedback

Report bugs and suggestions in [Issues](https://github.com/ccssyy888/codex-usage-meter/issues). Include your macOS and Codex CLI versions when reporting a bug. See [RELEASING.md](RELEASING.md) for the maintainer release process.

## License

[MIT](LICENSE) © 2026 ccssyy888

An independent, unofficial project, not affiliated with or endorsed by OpenAI. “OpenAI” and “Codex” are trademarks of their respective owner.
