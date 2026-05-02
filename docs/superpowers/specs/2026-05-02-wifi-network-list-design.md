# Wi-Fi Network List in Popover — Design Spec

## Summary

Add an interactive Wi-Fi network list to the left-click popover, allowing users to see available networks and join them (including password entry for secured networks). The list shares space with the history chart via a segmented control.

## Decisions

| Decision | Choice |
|---|---|
| Interaction | Fully interactive — view networks, join open/secured with password |
| Placement | Segmented control (Chart \| Networks) swaps the content area |
| Row style | macOS-style: Wi-Fi icon, SSID, lock badge, 4-bar signal strength |
| Password entry | Inline expand below the clicked row |
| Scanning | On-demand (popover open) + periodic background (every 15s) |
| Architecture | `NetworkScanner` singleton following `ConnectivityChecker`/`HistoryStore` pattern |

## Components

### CWNetworkInfo

Lightweight Sendable model struct:

| Field | Type |
|---|---|
| ssid | String |
| bssid | String? |
| rssi | Int (dBm, typically -30 to -100) |
| security | String ("none", "WEP", "WPA", "WPA2", "WPA3") |
| isCurrentNetwork | Bool |

### NetworkScanner (singleton)

- Wraps `CWInterface.scanForNetworks(withSSID:nil, includeHidden:false)`
- Maps `CWNetwork` → `CWNetworkInfo`, sorts by RSSI descending, marks current network
- Dedicated serial `DispatchQueue` for scanning (same pattern as `HistoryStore`)
- `@Published var networks: [CWNetworkInfo]` for SwiftUI binding
- `@Published var isScanning: Bool`
- Error handling: scan failures surface as empty results + error state; Wi-Fi off returns empty array
- Respects location authorization via `SSIDManager.shared.isAuthorized`

### NetworkListView (SwiftUI)

- Rendered inside the segmented control's "Networks" tab
- Content area: same dimensions as the chart it replaces (840×240pt)
- Rows sorted by signal strength, current network pinned at top with checkmark + subtle green background
- Row layout: checkmark (if current) → SF Symbol `"wifi"` → SSID → lock icon (if secured) → 4-bar signal indicator
- Signal strength to bars mapping:
  - Excellent (-30 to -60): 4 bars
  - Good (-61 to -70): 3 bars
  - Fair (-71 to -80): 2 bars
  - Weak (-81 to -90): 1 bar
  - Very weak (< -90): 0 bars (shown, not hidden)
- "Scanning…" spinner while scan runs
- "Other Networks…" row at bottom for hidden SSIDs (expands to SSID + security + password fields)
- Empty states: "Wi-Fi is off" (when powered off), "No networks found" (scan returned empty), location permission prompt (when not authorized)

### Connection Flow

**Open network:** tap row → "Connecting…" replaces signal bars → `CWInterface.associate(to:password:nil)` → success ("Connected" briefly, list refreshes) or failure (inline error)

**Secured network:** tap row → inline expand below row with password field + Join button → validate non-empty → "Connecting…" → `associate(to:password:)` → same success/failure

**Failure messages (inline, below row):** "Incorrect password", "Connection timed out", "Unable to join network"

### Segmented Control

- Replaces the status header + chart area in `HistoryPopoverView`
- Two segments: "Chart" | "Networks"
- Default selection: "Networks" (since this is the primary new feature)
- Chart tab renders existing `HistoryChartView`
- Networks tab renders `NetworkListView`
- Selection state preserved per popover session (resets on close)

### Background Scanning

- New periodic timer in `AppState`, separate from the connectivity check timer
- Default interval: 15 seconds
- Only scans when Wi-Fi is powered on
- Skips scan if popover is currently open (to avoid interrupting on-demand scan)
- Results cached in `NetworkScanner.networks` so popover shows last scan instantly

## Permissions & Entitlements

- `Online Indicator.entitlements` needs `com.apple.developer.networking.Wi-Fi` = `true`
- Location authorization already handled by `SSIDManager` (CoreLocation)
- `NetworkScanner` checks `SSIDManager.shared.isAuthorized` before scanning; if not authorized, the view shows the existing "Requires Location Access" prompt pattern

## Out of Scope

- Connecting to enterprise/WPA-Enterprise networks (802.1X)
- "Create Network…" (hosting a hotspot)
- Multi-interface scanning (Ethernet vs Wi-Fi distinction)
- Saved/preferred network management (deferring to macOS system preferences)
- Keeping the network list alive while connected to a different network
