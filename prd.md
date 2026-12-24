# PRD: Connection History & Left-Click Menu

## Feature 1: Connection Status History & Uptime Chart

### Problem
Online Indicator currently shows only the *current* connection status. Users have no way to see how reliable their internet connection has been over time, making it hard to diagnose intermittent issues or report uptime to their ISP.

### Solution
Persist each connectivity check result to a local SQLite database and render an uptime timeline chart in a left-click popover anchored to the menu bar icon. The popover combines the chart (top) with the existing menu items (bottom). Clicking the menu bar icon toggles the popover; clicking outside, pressing Escape, or clicking the icon again dismisses it.

### Functional Requirements

#### 1.1 SQLite Storage

- **Schema** — Single `connection_log` table:

| Column | Type | Notes |
|---|---|---|
| `id` | INTEGER PRIMARY KEY AUTOINCREMENT | |
| `timestamp` | INTEGER | Unix epoch in milliseconds |
| `status` | TEXT | One of `connected`, `blocked`, `noNetwork` |
| `latency_ms` | INTEGER | HTTP response latency when connected, NULL otherwise |
| `ssid` | TEXT | Wi-Fi SSID at time of check, NULL if unavailable |
| `probe_url` | TEXT | The URL that was checked |

- **Write behavior** — Insert a row at the end of every `AppState.checkConnection()` cycle (both periodic and on-demand). Latency is captured in `ConnectivityChecker` by measuring elapsed time around the HTTP request (`Date()` before and after).
- **Index** — `CREATE INDEX idx_connection_log_timestamp ON connection_log(timestamp)` to support efficient range queries.
- **Retention** — Keep all rows indefinitely. Add a "Clear History" button in Settings → General → Monitoring with a confirmation alert.
- **Location** — Store the SQLite file at `~/Library/Application Support/OnlineIndicator/history.db`.
- **Library** — Use the system-provided `SQLite3` C API (already available on macOS, no dependency needed). Wrapped in a Swift singleton (`HistoryStore`).
- **Thread safety** — `HistoryStore` uses a dedicated serial `DispatchQueue` to serialize all reads and writes.
- **Testing** — `HistoryStore` has a secondary initializer `init(testPath: String)` that accepts `":memory:"` for an in-memory database, enabling fast, isolated unit tests.

#### 1.2 Uptime Chart

- **Placement** — Left-click popover (anchored to the menu bar icon), above the menu items.
- **Chart type** — Horizontal scrollable timeline using Swift Charts (`BarMark`). Each bar represents a time bucket, color-coded by status.
- **Empty state** — When no history data exists (first launch or after clearing), show "No connection history yet. Data will appear after the first connectivity check."
- **Time range selector** — Segmented picker at the top of the chart area:
  - 1 Hour (1-minute buckets)
  - 6 Hours (5-minute buckets)
  - 24 Hours (5-minute buckets) — default
  - 7 Days (5-minute buckets)
  - All Time (30-minute buckets)
- **Summary stats** — Three cards above the chart:
  - **Uptime %** — `connected` rows / total rows
  - **Avg Latency** — mean of `latency_ms` where status = `connected`
  - **Total Outages** — count of transitions *out of* `connected` (i.e., `connected` → `blocked` or `connected` → `noNetwork`). Does not count `blocked` ↔ `noNetwork` transitions.
- **Colors** — Chart uses the user's configured status colors from `IconPreferences` so the chart matches the menu bar icon.
- **Interactivity** — Swift Charts' `.chartOverlay` with `DragGesture(minimumDistance: 0)` provides hover tracking. Hovering over a segment shows a tooltip with the time range and status. Tooltip is clamped to stay within the chart bounds.

#### 1.3 Performance Considerations

- For ranges beyond 24 hours, aggregate to buckets on read: 5-minute buckets for 7-day range, 30-minute buckets for All time. Raw rows are preserved; only the chart query buckets.
- Implement bucketing in SQL with `GROUP BY` on floored timestamps. Within each bucket, take the most severe status (noNetwork > blocked > connected) to ensure outages are visible at any zoom level.
- Consecutive same-status buckets are merged via `HistoryChartView.mergeConsecutive(_:bucketMs:)` for cleaner chart rendering (no hairline gaps). This is a static method that returns `[ChartSegment]` with `startTime`, `endTime`, and `status`.

#### 1.4 Popover Layout

The left-click popover (840pt wide, variable height) contains:
1. **Status header** — colored dot + status label ("Connected" / "Blocked" / "No Network")
2. **Chart area** — 840×440pt, with time range picker, stats cards, and timeline
3. **Divider**
4. **Menu items** — Wi-Fi toggle switch, Wi-Fi Settings…, Network section header, Wi-Fi name (if enabled), IPv4/IPv6 addresses (copy on click), Settings, Quit, app name + version

#### 1.5 Popover Dismissal

- Uses `NSPopover` with `.applicationDefined` behavior (not `.transient`) to support persistent display.
- `PopoverManager` manages popover lifecycle with a `showPersistent` / `dismiss` API.
- Outside-click dismissal: `PopoverManager` installs an observer for `NSApplication.didResignActiveNotification`. When the app resigns active state (user clicks elsewhere), the popover is dismissed.
- `NSApp.activate(ignoringOtherApps: true)` is called with a brief delay after showing the popover so the current click doesn't immediately deactivate the app.
- Clicking the menu bar icon again while the popover is open dismisses it (toggle behavior).
- **Why this approach**: `LSUIElement = YES` apps cannot use `.transient` popover behavior — the app never becomes key, so `.transient` never receives the deactivation event. The `didResignActiveNotification` observer is the simplest approach that works without accessibility permissions.

### Out of Scope
- Export/CSV download (can be added later)
- Real-time chart updates while the popover is closed
- Multi-interface tracking (Ethernet vs Wi-Fi distinction)

---

## Feature 2: Left Click Opens History Popover

### Problem
Previously the default left-click action opened Wi-Fi System Settings and right-click opened the app menu. This is non-standard for macOS menu bar apps — users expect a left click on the status item to reveal the primary interaction.

### Solution
Left click defaults to showing the history + menu popover. Right click defaults to opening Wi-Fi Settings. The NSMenu is still accessible and can be assigned to either click in Settings.

### Functional Requirements

#### 2.1 Default Change

- `leftClickAction` default changed from `"wifi"` to `"historyPopover"`.
- `rightClickAction` default changed from `"menu"` to `"wifi"`.
- `"historyPopover"` action added to left-click options in Settings (labeled "Show History").
- Available left-click actions: Show History, None, Open Wi-Fi Settings, Open Network Settings, Check Connection Now, Toggle Wi-Fi On/Off.
- Available right-click actions: Online Indicator Settings, Online Indicator Menu. Right-click options also include the full set of left-click options via the swap feature.

#### 2.2 Migration

- For users who have **never customized** their click actions (keys are unset), the new defaults take effect automatically on next launch via `UserDefaults.register(defaults:)`.
- For users who **have customized** their click actions (keys are explicitly set), their existing choices are preserved and unaffected.

---

## Feature 3: Test Suite

### Problem
HistoryStore and the chart's merge logic are data-processing code with clear input/output contracts. Manual verification through the UI is slow and misses edge cases.

### Solution
A standalone Swift test file (`Tests/HistoryStoreTests.swift`) with a minimal test harness (not XCTest-based). Compiled and run via `swiftc` against the production source files.

### Test Harness
- Custom `test()`, `assertEqual()`, `assertTrue()`, `assertFalse()`, `assertNil()`, `assertNotNil()` functions.
- `TestError` enum for assertion failures and timeouts.
- `Flag` reference type to bridge async completions without Swift exclusive-access violations.
- `RunLoop.current.run(mode:before:)` used to pump the main run loop while waiting for `DispatchQueue.main.async` completions from `HistoryStore`.

### Tests — HistoryStore (7 tests)
1. **insert and query buckets** — Verifies records are inserted and queryBuckets returns correct severity-ordered buckets.
2. **query stats computes correct uptime and latency** — Verifies totalRows, connectedRows, and avgLatencyMs.
3. **query stats detects outage transitions** — Verifies connected→blocked is counted as an outage, blocked→noNetwork is not.
4. **query segments returns raw records ordered by timestamp** — Verifies segment fields match inserted data (id, timestamp, status, latencyMs, ssid).
5. **clear all removes all records** — Verifies rows exist before clear and are gone after.
6. **bucket severity: noNetwork wins over blocked and connected** — Verifies the severity ordering in bucketed queries.
7. **range filter excludes records outside time range** — Verifies only rows within the time range are returned.

### Tests — mergeConsecutive (6 tests)
1. **single bucket returns one segment**
2. **consecutive same status are merged**
3. **different statuses produce separate segments**
4. **alternating statuses are not merged**
5. **adjacent same-status blocks are merged correctly**
6. **empty input returns empty output**

### Build & Run
```bash
swiftc -sdk $(xcrun --sdk macosx --show-sdk-path) \
  -framework Foundation -lsqlite3 \
  Tests/HistoryStoreTests.swift \
  "Online Indicator/HistoryStore.swift" \
  -o /tmp/history_tests && /tmp/history_tests
```

---

## Implementation Summary

| # | Change | Files |
|---|---|---|
| 1 | `HistoryRecord` model + `HistoryStore` SQLite singleton (create, insert, query buckets/stats/segments, clear) | [HistoryStore.swift](Online Indicator/HistoryStore.swift) |
| 2 | `ConnectivityChecker` captures HTTP latency via `Date()` before/after request | [ConnectivityChecker.swift](Online Indicator/ConnectivityChecker.swift) |
| 3 | `AppState` records every check result via `HistoryStore.insert()` | [AppState.swift](Online Indicator/AppState.swift) |
| 4 | `HistoryChartView` — Swift Charts `BarMark`, time range picker, stats, hover tooltip, empty state, `mergeConsecutive` | [HistoryChartView.swift](Online Indicator/HistoryChartView.swift) |
| 5 | `HistoryPopoverView` — left-click popover with chart + menu items (Wi-Fi toggle, IP rows, etc.) | [HistoryPopoverView.swift](Online Indicator/HistoryPopoverView.swift) |
| 6 | `PopoverManager` — NSPopover lifecycle, `.applicationDefined` behavior, `didResignActiveNotification` dismissal, toggle support | [PopoverManager.swift](Online Indicator/PopoverManager.swift) |
| 7 | "Clear History" button in Settings → General → Monitoring with confirmation alert | [SettingsView.swift](Online Indicator/SettingsView.swift) |
| 8 | Swapped click defaults (`leftClickAction` = `"historyPopover"`, `rightClickAction` = `"wifi"`) | [Online-IndicatorApp.swift](Online Indicator/Online-IndicatorApp.swift) |
| 9 | Test suite (13 tests: 7 HistoryStore + 6 mergeConsecutive) with standalone harness | [Tests/HistoryStoreTests.swift](Tests/HistoryStoreTests.swift) |

---

## Acceptance Criteria

- [x] Every connectivity check (periodic and on-demand) writes a row to `history.db`
- [x] Left-click popover shows the chart with correct color-coded status segments
- [x] Chart is above the menu items in the popover
- [x] Time range picker filters correctly across all ranges (1h/6h/24h/7d/All Time)
- [x] Summary stats (uptime %, avg latency, outage count) update with the selected range
- [x] Hover tooltip on chart shows segment details
- [x] "Clear History" in Settings → General deletes all rows after confirmation
- [x] Empty state shown when no history data exists
- [x] Left click on the menu bar icon opens the combined history + menu popover (fresh install)
- [x] Right click opens Wi-Fi Settings (fresh install)
- [x] Existing users with custom click settings are not affected
- [x] Popover dismisses on outside click (via `didResignActiveNotification`)
- [x] Popover toggles: clicking the icon again while open dismisses it
- [x] Escape key dismisses the popover
- [x] All 13 tests pass (7 HistoryStore + 6 mergeConsecutive)
