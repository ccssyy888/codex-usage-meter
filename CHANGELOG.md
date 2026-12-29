# Changelog

## 0.3.1 — 2026-12-29

- Reconnect the meter's local Codex process when a previously working sign-in expires. Clear old account data and back off if the fresh connection still cannot sign in.
- Use the matching Codex quota from the same response when the main entry lacks a usable window. Preserve actual zero balances and weekly-only plans.
- Check quota at reset time, coalescing overlapping windows and respecting pending requests and rate limits.
- Show refresh progress and the remaining wait before a manual refresh or automatic retry.
- Keep valid reset credit details when a row is malformed. Retry missing dates while the panel is open.
- Detect short tasks that start and finish between checks in tracked sessions. Resolve the selected executable path once per process scan.

## 0.3.0 — 2026-12-17

- Show the actual quota windows returned by Codex. Weekly-only accounts now see the weekly percentage in the menu bar, tooltip, and panel. When both windows are present, the five-hour percentage takes priority.
- Show the plan name when recognized. Resize the panel as quota windows and reset credits change.
- Fetch reset counts in the background and expiry dates on demand. Cache details in memory for up to an hour, label a missing count with the last known time for the same account, and clear old details on account changes or an explicit zero.
- Poll every 3 minutes during local work and every 15 minutes when idle. Combine task-completion refreshes, avoid concurrent reads, and back off after failures. Opening the panel refreshes quota data at least 2 minutes old.
- Look for a bundled CLI in ChatGPT.app and Codex.app if no selected or standalone executable is available.
- Refresh English and Simplified Chinese screenshots and menu bar activity previews.

## 0.2.0 — 2026-09-13

- Evaporate small grains upward from the menu bar badge while a local Codex task is in progress; stop when the task completes or is interrupted.
- Detect task lifecycle events in session files held open for writing by live Codex processes, checking once per second. Support overlapping tasks and remove activity when the writer exits.
- Read lifecycle fields locally without storing or uploading message content; do not traverse session history directories. Update privacy documentation for this additional data source.
- Enlarge evaporating grains to 1.8–2.6 points, retain their contrast through most of the upward travel, and reserve a fixed 29-point icon width for menu-bar visibility. Keep quota digits legible, stop the animation timer when idle, and respect macOS Reduce Motion.
- Skip content reads for unchanged files. Open activity files read-only without following leaf symlinks, and reject special files or files owned by another user.
- Add `--demo --demo-activity` for an animation preview without running real tasks or consuming tokens.

## 0.1.6

- Disable remote control before the quota-only app-server starts, including on Codex CLI versions where the legacy `remote_control` feature flag has been removed.

## 0.1.5

- Explicitly disable Codex remote control in the quota-only app-server launched by the meter, preventing it from competing with ChatGPT's remote connection.
- Add regression coverage for the isolated app-server launch arguments.

## 0.1.4

- Replace the hexagonal quota tank and separate percentage label with one compact six-lobed menu bar badge.
- Show the remaining five-hour quota as a tightly spaced cut-out number inside the badge, reducing menu bar width while keeping the value visible at a glance.

## 0.1.3

- Replace the static menu bar mark with a compact hexagonal quota tank that fills from bottom to top as the five-hour allowance changes.
- Keep unavailable quota data visually distinct with an empty template icon that adapts cleanly to macOS menu bar appearances.

## 0.1.2

- Rename the Simplified Chinese reset-credit section to “额度重置” and use “次” consistently for its count and item labels.
- Recover more reliably when the Codex app-server process terminates, without scheduling duplicate reconnect paths.
- Refresh the English and Simplified Chinese product screenshots and polish the project documentation.
- Add a release-synchronization policy and stronger post-publish verification steps.

## 0.1.1

- Add prominent macOS download and checksum links to both README files.
- Document how to open the non-notarized build using macOS Privacy & Security settings.
- Treat invalid negative reset-credit counts as zero instead of constructing invalid placeholder rows.
- Redact credentials embedded in quoted JSON diagnostics.
- Produce a cleaner universal ZIP and verify the packaged app and checksum during CI.

## 0.1.0

- Show five-hour and weekly Codex quota in the macOS menu bar.
- List every available reset credit with its own expiry time.
- Read data through the local Codex app-server without parsing credentials or log files.
- Support English and Simplified Chinese.
- Reconnect automatically after app-server interruptions.
