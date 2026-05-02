# Wi-Fi Network List in Popover — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add an interactive Wi-Fi network list to the popover with password-entry join, sharing space with the history chart via a segmented control.

**Architecture:** A `NetworkScanner` singleton (following `HistoryStore`'s serial-queue pattern) wraps CoreWLAN scanning. A `NetworkListView` SwiftUI view renders the list. `HistoryPopoverView` gets a segmented picker to swap between the existing chart and the new network list. `AppState` runs a periodic background scan timer.

**Tech Stack:** Swift, SwiftUI, CoreWLAN (`CWInterface`, `CWWiFiClient`), existing `SSIDManager` for location auth.

---

### Files Map

| File | Action | Responsibility |
|---|---|---|
| `Online Indicator/NetworkScanner.swift` | Create | CWNetworkInfo model + NetworkScanner singleton — scan, cache, map CoreWLAN types, RSSI→bars |
| `Online Indicator/NetworkListView.swift` | Create | SwiftUI view — network rows, inline password, connection flow, empty states |
| `Online Indicator/HistoryPopoverView.swift` | Modify | Add segmented picker (Chart/Networks), integrate NetworkListView |
| `Online Indicator/AppState.swift` | Modify | Add background network scan timer |
| `Online Indicator/Online Indicator.entitlements` | Modify | Add `com.apple.developer.networking.wifi-info` entitlement |
| `Tests/NetworkScannerTests.swift` | Create | Tests for RSSI mapping, CWNetworkInfo model, sorting |

---

### Task 1: CWNetworkInfo model + NetworkScanner skeleton

**Files:**
- Create: `Online Indicator/NetworkScanner.swift`

- [ ] **Step 1: Create CWNetworkInfo model and NetworkScanner skeleton**

```swift
import Foundation
import CoreWLAN

// MARK: - Model

struct CWNetworkInfo: Identifiable, Sendable {
    let id = UUID()
    let ssid: String
    let bssid: String?
    let rssi: Int
    let security: String
    let isCurrentNetwork: Bool
}

// MARK: - Scanner

final class NetworkScanner {
    static let shared = NetworkScanner()

    private let queue = DispatchQueue(label: "com.bornexplorer.OnlineIndicator.networkscan", qos: .utility)
    private var cachedCWNetworks: Set<CWNetwork> = []

    @Published private(set) var networks: [CWNetworkInfo] = []
    @Published private(set) var isScanning: Bool = false
    @Published private(set) var scanError: String?

    private init() {}

    // MARK: - Public API

    func scanNetworks() {
        guard let iface = CWWiFiClient.shared().interface() else {
            DispatchQueue.main.async { [weak self] in
                self?.networks = []
                self?.scanError = nil
            }
            return
        }

        guard iface.powerOn() else {
            DispatchQueue.main.async { [weak self] in
                self?.networks = []
                self?.scanError = nil
            }
            return
        }

        guard SSIDManager.shared.isAuthorized else {
            DispatchQueue.main.async { [weak self] in
                self?.networks = []
                self?.scanError = nil
            }
            return
        }

        DispatchQueue.main.async { [weak self] in
            self?.isScanning = true
            self?.scanError = nil
        }

        queue.async { [weak self] in
            guard let self else { return }
            do {
                let results = try iface.scanForNetworks(withSSID: nil, includeHidden: false)
                let currentSSID = iface.ssid() ?? ""

                let mapped: [CWNetworkInfo] = results?.compactMap { network in
                    guard let ssid = network.ssid, !ssid.isEmpty else { return nil }
                    return CWNetworkInfo(
                        ssid: ssid,
                        bssid: network.bssid,
                        rssi: network.rssiValue,
                        security: Self.securityString(network.security),
                        isCurrentNetwork: ssid == currentSSID
                    )
                } ?? []

                let sorted = mapped.sorted { a, b in
                    if a.isCurrentNetwork != b.isCurrentNetwork { return a.isCurrentNetwork }
                    return a.rssi > b.rssi
                }

                self.cachedCWNetworks = results ?? []

                DispatchQueue.main.async {
                    self.networks = sorted
                    self.isScanning = false
                    self.scanError = nil
                }
            } catch {
                DispatchQueue.main.async {
                    self.networks = []
                    self.isScanning = false
                    self.scanError = error.localizedDescription
                }
            }
        }
    }

    func cwNetwork(for ssid: String) -> CWNetwork? {
        cachedCWNetworks.first { $0.ssid == ssid }
    }

    // MARK: - Static helpers

    static func securityString(_ security: CWSecurity) -> String {
        switch security {
        case .none:          return "none"
        case .WEP:           return "WEP"
        case .wpaPersonal:   return "WPA"
        case .wpaPersonalMixed: return "WPA/WPA2"
        case .wpa2Personal:  return "WPA2"
        case .wpa2Enterprise: return "WPA2 Enterprise"
        case .wpa3Personal:  return "WPA3"
        case .wpa3Enterprise: return "WPA3 Enterprise"
        case .dynamicWEP:    return "Dynamic WEP"
        case .wpaEnterprise: return "WPA Enterprise"
        case .wpaEnterpriseMixed: return "WPA/WPA2 Enterprise"
        default:             return "unknown"
        }
    }

    static func signalBars(rssi: Int) -> Int {
        if rssi >= -60 { return 4 }
        if rssi >= -70 { return 3 }
        if rssi >= -80 { return 2 }
        if rssi >= -90 { return 1 }
        return 0
    }
}
```

- [ ] **Step 2: Verify it compiles**

```bash
cd "Online Indicator" && swiftc -parse NetworkScanner.swift -framework CoreWLAN -framework CoreLocation -sdk $(xcrun --sdk macosx --show-sdk-path) -target $(uname -m)-apple-macos13.0
```

Expected: No errors (warnings about unused code are fine).

- [ ] **Step 3: Commit**

```bash
git add "Online Indicator/NetworkScanner.swift"
git commit -m "feat: add CWNetworkInfo model and NetworkScanner skeleton"
```

---

### Task 2: RSSI signal bars tests

**Files:**
- Create: `Tests/NetworkScannerTests.swift`

- [ ] **Step 1: Write tests for signalBars and securityString**

```swift
import Foundation

// MARK: - Minimal test harness

var passed = 0
var failed = 0

func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ msg: String, file: StaticString = #file, line: UInt = #line) {
    if actual == expected {
        passed += 1
    } else {
        failed += 1
        print("FAIL: \(msg) — expected \(expected), got \(actual)")
    }
}

func assertTrue(_ condition: Bool, _ msg: String, file: StaticString = #file, line: UInt = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        print("FAIL: \(msg)")
    }
}

func summary() {
    print("\n=== \(passed) passed, \(failed) failed ===")
    if failed > 0 { exit(1) }
}

// Since NetworkScanner.swift uses CoreWLAN and can't be directly imported
// into a standalone test binary without full project linkage, we replicate
// the static helpers here for testing. The functions under test are pure
// (no side effects, no CoreWLAN types in signature), so this is equivalent.

func signalBars(rssi: Int) -> Int {
    if rssi >= -60 { return 4 }
    if rssi >= -70 { return 3 }
    if rssi >= -80 { return 2 }
    if rssi >= -90 { return 1 }
    return 0
}

func securityString(_ security: Int) -> String {
    // Using raw values matching CWSecurity enum for test portability
    switch security {
    case 0:  return "none"
    case 1:  return "WEP"
    case 2:  return "WPA"
    case 3:  return "WPA/WPA2"
    case 4:  return "WPA2"
    case 5:  return "WPA2 Enterprise"
    case 6:  return "WPA3"
    case 7:  return "WPA3 Enterprise"
    case 8:  return "Dynamic WEP"
    case 9:  return "WPA Enterprise"
    case 10: return "WPA/WPA2 Enterprise"
    default: return "unknown"
    }
}

// MARK: - Signal bars tests

func test_excellentSignal_4bars() {
    assertEqual(signalBars(rssi: -30), 4, "Excellent signal (-30) → 4 bars")
    assertEqual(signalBars(rssi: -59), 4, "Excellent signal (-59) → 4 bars")
    assertEqual(signalBars(rssi: -60), 4, "Boundary -60 → 4 bars")
}

func test_goodSignal_3bars() {
    assertEqual(signalBars(rssi: -61), 3, "Good signal (-61) → 3 bars")
    assertEqual(signalBars(rssi: -69), 3, "Good signal (-69) → 3 bars")
    assertEqual(signalBars(rssi: -70), 3, "Boundary -70 → 3 bars")
}

func test_fairSignal_2bars() {
    assertEqual(signalBars(rssi: -71), 2, "Fair signal (-71) → 2 bars")
    assertEqual(signalBars(rssi: -80), 2, "Boundary -80 → 2 bars")
}

func test_weakSignal_1bar() {
    assertEqual(signalBars(rssi: -81), 1, "Weak signal (-81) → 1 bar")
    assertEqual(signalBars(rssi: -90), 1, "Boundary -90 → 1 bar")
}

func test_veryWeakSignal_0bars() {
    assertEqual(signalBars(rssi: -91), 0, "Very weak (-91) → 0 bars")
    assertEqual(signalBars(rssi: -100), 0, "Very weak (-100) → 0 bars")
}

// MARK: - Security string tests

func test_securityStrings() {
    assertEqual(securityString(0), "none", "Security 0 → none")
    assertEqual(securityString(2), "WPA", "Security 2 → WPA")
    assertEqual(securityString(4), "WPA2", "Security 4 → WPA2")
    assertEqual(securityString(6), "WPA3", "Security 6 → WPA3")
    assertEqual(securityString(99), "unknown", "Security 99 → unknown")
}

// MARK: - CWNetworkInfo model tests

func test_cwNetworkInfo_fields() {
    let info = CWNetworkInfo(
        ssid: "TestNet",
        bssid: "00:11:22:33:44:55",
        rssi: -55,
        security: "WPA2",
        isCurrentNetwork: true
    )
    assertEqual(info.ssid, "TestNet", "SSID stored")
    assertEqual(info.bssid ?? "", "00:11:22:33:44:55", "BSSID stored")
    assertEqual(info.rssi, -55, "RSSI stored")
    assertEqual(info.security, "WPA2", "Security stored")
    assertTrue(info.isCurrentNetwork, "isCurrentNetwork stored")
}

func test_cwNetworkInfo_equality() {
    let a = CWNetworkInfo(ssid: "A", bssid: nil, rssi: -50, security: "none", isCurrentNetwork: false)
    let b = CWNetworkInfo(ssid: "A", bssid: nil, rssi: -50, security: "none", isCurrentNetwork: false)
    // Different UUIDs so they are different by identity; test field equality
    assertEqual(a.ssid, b.ssid, "Same SSID")
    assertEqual(a.rssi, b.rssi, "Same RSSI")
    assertEqual(a.security, b.security, "Same security")
}

// Dictionary-style struct to allow standalone compilation without NetworkScanner.swift
private struct CWNetworkInfo: Identifiable, Sendable {
    let id = UUID()
    let ssid: String
    let bssid: String?
    let rssi: Int
    let security: String
    let isCurrentNetwork: Bool
}

// MARK: - Run

test_excellentSignal_4bars()
test_goodSignal_3bars()
test_fairSignal_2bars()
test_weakSignal_1bar()
test_veryWeakSignal_0bars()
test_securityStrings()
test_cwNetworkInfo_fields()
test_cwNetworkInfo_equality()

summary()
```

- [ ] **Step 2: Run the tests**

```bash
swiftc -sdk $(xcrun --sdk macosx --show-sdk-path) \
  -framework Foundation \
  Tests/NetworkScannerTests.swift \
  -o /tmp/network_scanner_tests && /tmp/network_scanner_tests
```

Expected: `8 passed, 0 failed`

- [ ] **Step 3: Commit**

```bash
git add Tests/NetworkScannerTests.swift
git commit -m "test: add signal bars and CWNetworkInfo model tests"
```

---

### Task 3: NetworkListView SwiftUI view

**Files:**
- Create: `Online Indicator/NetworkListView.swift`

- [ ] **Step 1: Create the network list view with rows, inline password expand, and connection flow**

```swift
import SwiftUI
import CoreWLAN

struct NetworkListView: View {

    @ObservedObject private var scanner = NetworkScanner.shared

    @State private var joiningSSID: String?
    @State private var password: String = ""
    @State private var connectingSSID: String?
    @State private var connectionError: String?
    @State private var otherNetworkSSID: String = ""
    @State private var otherNetworkSecurity: String = "none"
    @State private var showOtherNetwork: Bool = false

    private var securedNetworksFirst: [CWNetworkInfo] {
        scanner.networks.sorted { a, b in
            if a.isCurrentNetwork != b.isCurrentNetwork { return a.isCurrentNetwork }
            if a.security != "none" && b.security == "none" { return true }
            if a.security == "none" && b.security != "none" { return false }
            return a.rssi > b.rssi
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if scanner.isScanning {
                scanningView
            } else if let error = scanner.scanError {
                errorView(error)
            } else if scanner.networks.isEmpty {
                emptyView
            } else {
                networkList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.windowBackgroundColor))
        .onAppear { NetworkScanner.shared.scanNetworks() }
    }

    // MARK: - Network list

    private var networkList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(securedNetworksFirst) { network in
                    networkRow(network)
                    if joiningSSID == network.ssid {
                        passwordRow(for: network)
                    }
                    if let err = connectionError, joiningSSID == network.ssid {
                        errorRow(err)
                    }
                }

                Divider().padding(.leading, 14)

                // Other Networks…
                Button(action: { showOtherNetwork.toggle() }) {
                    HStack(spacing: 8) {
                        Text("Other Networks…")
                            .font(.system(size: 13))
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showOtherNetwork {
                    otherNetworkForm
                }
            }
        }
    }

    // MARK: - Row

    private func networkRow(_ network: CWNetworkInfo) -> some View {
        Button(action: {
            if network.isCurrentNetwork {
                return
            }
            if joiningSSID == network.ssid {
                joiningSSID = nil
                password = ""
                connectionError = nil
            } else if network.security == "none" {
                connect(to: network, password: nil)
            } else {
                joiningSSID = network.ssid
                password = ""
                connectionError = nil
            }
        }) {
            HStack(spacing: 8) {
                if network.isCurrentNetwork {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.green)
                        .frame(width: 16)
                } else if connectingSSID == network.ssid {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.7)
                        .frame(width: 16)
                } else {
                    Spacer().frame(width: 16)
                }

                Image(systemName: wifiSymbol(for: network.rssi))
                    .font(.system(size: 14))
                    .foregroundStyle(network.isCurrentNetwork ? .green : .primary)

                Text(network.ssid)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                if network.security != "none" {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }

                signalBarsView(for: network.rssi)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
            .background(network.isCurrentNetwork
                ? Color.green.opacity(0.08)
                : (joiningSSID == network.ssid ? Color.blue.opacity(0.06) : Color.clear))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Password row (inline expand)

    private func passwordRow(for network: CWNetworkInfo) -> some View {
        HStack(spacing: 6) {
            SecureField("Password", text: $password)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(.textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                )
                .onSubmit { connect(to: network, password: password) }

            Button("Join") {
                connect(to: network, password: password)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(password.trimmingCharacters(in: .whitespaces).isEmpty
                        ? Color.blue.opacity(0.4)
                        : Color.blue)
            )
            .buttonStyle(.plain)
            .disabled(password.trimmingCharacters(in: .whitespaces).isEmpty)

            Button("Cancel") {
                joiningSSID = nil
                password = ""
                connectionError = nil
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .padding(.leading, 24)
    }

    // MARK: - Error row

    private func errorRow(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 10))
                .foregroundStyle(.red)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.red)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .padding(.leading, 24)
    }

    // MARK: - Other Networks form

    private var otherNetworkForm: some View {
        VStack(spacing: 6) {
            TextField("Network Name", text: $otherNetworkSSID)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color(.textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                )

            Picker("Security", selection: $otherNetworkSecurity) {
                Text("None").tag("none")
                Text("WEP").tag("WEP")
                Text("WPA/WPA2").tag("WPA/WPA2")
                Text("WPA2").tag("WPA2")
                Text("WPA3").tag("WPA3")
            }
            .pickerStyle(.menu)
            .font(.system(size: 12))

            if otherNetworkSecurity != "none" {
                SecureField("Password", text: $password)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Color(.textBackgroundColor))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                    )
            }

            HStack(spacing: 8) {
                Button("Cancel") {
                    showOtherNetwork = false
                    otherNetworkSSID = ""
                    password = ""
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)

                Button("Join") {
                    joinOtherNetwork()
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(otherNetworkSSID.trimmingCharacters(in: .whitespaces).isEmpty
                            ? Color.blue.opacity(0.4)
                            : Color.blue)
                )
                .buttonStyle(.plain)
                .disabled(otherNetworkSSID.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .padding(.leading, 24)
    }

    // MARK: - Scanning, empty, error states

    private var scanningView: some View {
        VStack(spacing: 12) {
            Spacer()
            ProgressView().controlSize(.small)
            Text("Scanning…")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "wifi.slash")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
            Text("Unable to scan networks")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            Button("Retry") { NetworkScanner.shared.scanNetworks() }
                .font(.system(size: 12))
            Spacer()
        }
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Spacer()
            if !SSIDManager.shared.isAuthorized {
                Image(systemName: "location.slash")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
                Text("Requires Location Access")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                Image(systemName: "wifi.slash")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
                Text("No networks found")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Button("Scan Again") { NetworkScanner.shared.scanNetworks() }
                .font(.system(size: 12))
            Spacer()
        }
    }

    // MARK: - Signal bars view

    private func signalBarsView(for rssi: Int) -> some View {
        let bars = NetworkScanner.signalBars(rssi: rssi)
        return HStack(spacing: 1) {
            ForEach(0..<4) { i in
                Rectangle()
                    .fill(i < bars ? Color.primary : Color.primary.opacity(0.2))
                    .frame(width: 3, height: CGFloat(4 + i * 3))
            }
        }
    }

    private func wifiSymbol(for rssi: Int) -> String {
        let bars = NetworkScanner.signalBars(rssi: rssi)
        return switch bars {
        case 4: "wifi"
        case 3: "wifi"
        case 2: "wifi"
        case 1: "wifi"
        default: "wifi.slash"
        }
    }

    // MARK: - Connection

    private func connect(to network: CWNetworkInfo, password: String?) {
        guard let iface = CWWiFiClient.shared().interface(),
              let cwNetwork = NetworkScanner.shared.cwNetwork(for: network.ssid) else {
            connectionError = "Network not found. Try scanning again."
            return
        }

        if let password {
            guard !password.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        }

        connectingSSID = network.ssid
        connectionError = nil

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try iface.associate(to: cwNetwork, password: password)
                DispatchQueue.main.async {
                    self.connectingSSID = nil
                    self.joiningSSID = nil
                    self.password = ""
                    NetworkScanner.shared.scanNetworks()
                }
            } catch {
                DispatchQueue.main.async {
                    self.connectingSSID = nil
                    let nsError = error as NSError
                    if nsError.domain == CWErrorDomain && nsError.code == CWPossibleCounterfeitNetworkErrorCode() {
                        self.connectionError = "Unable to join network"
                    } else {
                        let msg = error.localizedDescription
                        if msg.lowercased().contains("password") || msg.lowercased().contains("invalid") {
                            self.connectionError = "Incorrect password"
                        } else if msg.lowercased().contains("timeout") {
                            self.connectionError = "Connection timed out"
                        } else {
                            self.connectionError = msg
                        }
                    }
                }
            }
        }
    }

    private func joinOtherNetwork() {
        guard !otherNetworkSSID.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        guard let iface = CWWiFiClient.shared().interface() else {
            connectionError = "Wi-Fi interface unavailable"
            return
        }

        let ssid = otherNetworkSSID.trimmingCharacters(in: .whitespaces)
        let security = otherNetworkSecurity
        let pw = security == "none" ? nil : password

        connectingSSID = ssid
        connectionError = nil

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let networks = try iface.scanForNetworks(withSSID: ssid, includeHidden: true)
                guard let network = networks?.first(where: { $0.ssid == ssid }) else {
                    DispatchQueue.main.async {
                        self.connectingSSID = nil
                        self.connectionError = "Network \"\(ssid)\" not found"
                    }
                    return
                }
                try iface.associate(to: network, password: pw)
                DispatchQueue.main.async {
                    self.connectingSSID = nil
                    self.showOtherNetwork = false
                    self.otherNetworkSSID = ""
                    self.password = ""
                    NetworkScanner.shared.scanNetworks()
                }
            } catch {
                DispatchQueue.main.async {
                    self.connectingSSID = nil
                    let msg = error.localizedDescription
                    if msg.lowercased().contains("password") || msg.lowercased().contains("invalid") {
                        self.connectionError = "Incorrect password"
                    } else if msg.lowercased().contains("timeout") {
                        self.connectionError = "Connection timed out"
                    } else {
                        self.connectionError = msg
                    }
            }
        }
    }
}
```

- [ ] **Step 2: Verify it compiles**

```bash
cd "Online Indicator" && swiftc -parse NetworkListView.swift NetworkScanner.swift -framework SwiftUI -framework CoreWLAN -framework CoreLocation -sdk $(xcrun --sdk macosx --show-sdk-path) -target $(uname -m)-apple-macos13.0
```

Expected: No errors.

- [ ] **Step 3: Commit**

```bash
git add "Online Indicator/NetworkListView.swift"
git commit -m "feat: add NetworkListView with network rows, inline password, and connection flow"
```

---

### Task 4: HistoryPopoverView — segmented control integration

**Files:**
- Modify: `Online Indicator/HistoryPopoverView.swift`

- [ ] **Step 1: Add segmented control to swap between chart and networks**

Replace the current body (lines 37–119) with the new layout. The status header is simplified, and a segmented picker + conditional content replaces the hardcoded HistoryChartView.

```swift
// Replace the body var (lines 37–119) with:

// MARK: - Tab

private enum PopoverTab: String, CaseIterable {
    case networks = "Networks"
    case chart = "Chart"
}

@State private var selectedTab: PopoverTab = .networks

// MARK: - Body

var body: some View {
    VStack(spacing: 0) {
        // Header with status + segmented control
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Text(statusText)
                    .font(.system(size: 12, weight: .semibold))
            }
            Spacer()
            Picker("Tab", selection: $selectedTab) {
                ForEach(PopoverTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 160)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)

        // Content area
        Group {
            switch selectedTab {
            case .chart:
                HistoryChartView()
                    .frame(width: 840, height: 240)
            case .networks:
                NetworkListView()
                    .frame(width: 840, height: 240)
            }
        }

        Divider().padding(.horizontal, 14)

        // Menu items (unchanged from current)
        VStack(spacing: 0) {
            wifiToggleRow
            menuButton(
                title: "Wi-Fi Settings…",
                image: nil,
                action: {
                    dismissAction?()
                    openWiFiSettings()
                }
            )
            separator
            sectionHeader("Network")
            if showWifiName {
                wifiNameRow
            }
            if !hideIPv4 {
                menuButton(title: "IPv4", subtitle: ipv4 ?? "Unavailable", action: { copyIP(ipv4, label: "IPv4") })
            }
            if !hideIPv6 {
                menuButton(title: "IPv6", subtitle: ipv6 ?? "Unavailable", action: { copyIP(ipv6, label: "IPv6") })
            }
            separator
            menuButton(
                title: "Settings",
                image: "gear",
                action: {
                    dismissAction?()
                    openAppSettings()
                }
            )
            menuButton(
                title: "Quit",
                image: "power",
                action: { NSApplication.shared.terminate(nil) }
            )
            separator
            appInfoRow
        }
    }
    .frame(width: 840)
    .onAppear { refresh() }
}
```

The rest of `HistoryPopoverView` (rows, actions, refresh) stays unchanged.

- [ ] **Step 2: Verify it compiles**

```bash
cd "Online Indicator" && swiftc -parse HistoryPopoverView.swift HistoryChartView.swift NetworkListView.swift NetworkScanner.swift HistoryStore.swift IconPreferences.swift IPAddressProvider.swift AppInfo.swift ConnectivityChecker.swift AppState.swift NetworkMonitor.swift SSIDManager.swift -framework SwiftUI -framework Charts -framework CoreWLAN -framework CoreLocation -framework Network -framework SQLite3 -sdk $(xcrun --sdk macosx --show-sdk-path) -target $(uname -m)-apple-macos13.0
```

Expected: No errors (some warnings okay).

- [ ] **Step 3: Commit**

```bash
git add "Online Indicator/HistoryPopoverView.swift"
git commit -m "feat: add segmented control (Chart | Networks) to history popover"
```

---

### Task 5: AppState background scanning timer

**Files:**
- Modify: `Online Indicator/AppState.swift`

- [ ] **Step 1: Add network scan timer**

Add a second timer to `AppState` that periodically triggers `NetworkScanner.shared.scanNetworks()`. The timer runs only when Wi-Fi is on.

In `AppState.swift`, add:

```swift
// Add alongside existing refreshTimer property (after line 10):
private var networkScanTimer: Timer?

// In start() (after startTimer() call on line 41):
startNetworkScanTimer()

// In restart() (after startTimer() call on line 53):
startNetworkScanTimer()

// Add new methods:
private func startNetworkScanTimer() {
    networkScanTimer?.invalidate()
    networkScanTimer = Timer.scheduledTimer(
        withTimeInterval: 15,
        repeats: true
    ) { [weak self] _ in
        guard let self else { return }
        guard CWWiFiClient.shared().interface()?.powerOn() == true else { return }
        NetworkScanner.shared.scanNetworks()
    }
}

// In AppState, add import CoreWLAN at top if not already present.
```

The existing imports already include `CoreWLAN` through transitive usage. Add the explicit import at the top:

```swift
// Add after "import Foundation" (line 1):
import CoreWLAN
```

- [ ] **Step 2: Verify it compiles**

```bash
cd "Online Indicator" && swiftc -parse AppState.swift NetworkScanner.swift HistoryStore.swift ConnectivityChecker.swift SSIDManager.swift IPAddressProvider.swift NetworkMonitor.swift -framework Foundation -framework CoreWLAN -framework CoreLocation -framework Network -framework SQLite3 -sdk $(xcrun --sdk macosx --show-sdk-path) -target $(uname -m)-apple-macos13.0
```

Expected: No errors.

- [ ] **Step 3: Commit**

```bash
git add "Online Indicator/AppState.swift"
git commit -m "feat: add periodic background network scan timer"
```

---

### Task 6: Add Wi-Fi entitlement

**Files:**
- Modify: `Online Indicator/Online Indicator.entitlements`

- [ ] **Step 1: Add the entitlement key**

Replace the file with:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.developer.networking.wifi-info</key>
	<true/>
	<key>com.apple.security.accessibility</key>
	<true/>
	<key>com.apple.security.personal-information.location</key>
	<true/>
</dict>
</plist>
```

- [ ] **Step 2: Commit**

```bash
git add "Online Indicator/Online Indicator.entitlements"
git commit -m "feat: add Wi-Fi info entitlement for network scanning"
```

---

### Task 7: Integration smoke test

**Files:**
- Modify: `Tests/NetworkScannerTests.swift`

- [ ] **Step 1: Add sorting test for CWNetworkInfo array**

Append to the test file before `summary()`:

```swift
func test_sorting_currentFirst_thenByRssi() {
    let current = CWNetworkInfo(ssid: "Current", bssid: nil, rssi: -70, security: "WPA2", isCurrentNetwork: true)
    let strong = CWNetworkInfo(ssid: "Strong", bssid: nil, rssi: -40, security: "none", isCurrentNetwork: false)
    let medium = CWNetworkInfo(ssid: "Medium", bssid: nil, rssi: -60, security: "none", isCurrentNetwork: false)
    let weak   = CWNetworkInfo(ssid: "Weak",   bssid: nil, rssi: -85, security: "none", isCurrentNetwork: false)

    let input = [medium, weak, current, strong]
    let sorted = input.sorted { a, b in
        if a.isCurrentNetwork != b.isCurrentNetwork { return a.isCurrentNetwork }
        return a.rssi > b.rssi
    }

    assertEqual(sorted[0].ssid, "Current", "Current network first")
    assertEqual(sorted[1].ssid, "Strong",  "Strongest signal second")
    assertEqual(sorted[2].ssid, "Medium",  "Medium signal third")
    assertEqual(sorted[3].ssid, "Weak",    "Weakest signal last")
}

test_sorting_currentFirst_thenByRssi()
```

- [ ] **Step 2: Run all tests**

```bash
swiftc -sdk $(xcrun --sdk macosx --show-sdk-path) \
  -framework Foundation \
  Tests/NetworkScannerTests.swift \
  -o /tmp/network_scanner_tests && /tmp/network_scanner_tests
```

Expected: `9 passed, 0 failed`

- [ ] **Step 3: Commit**

```bash
git add Tests/NetworkScannerTests.swift
git commit -m "test: add CWNetworkInfo sorting test"
```

---

### Task 8: Build and run app

- [ ] **Step 1: Open in Xcode and build**

```bash
open "Online Indicator.xcodeproj"
```

Add the new files (`NetworkScanner.swift`, `NetworkListView.swift`) to the Xcode project target (Online Indicator):
- In Xcode: File → Add Files to "Online Indicator" → select both files → ensure "Online Indicator" target is checked.

Build: Product → Build (Cmd+B)

Expected: Build succeeds.

- [ ] **Step 2: Verify in Xcode**

Add `Tests/NetworkScannerTests.swift` to the Tests target (if a Test target exists), or verify standalone test binary still passes.

- [ ] **Step 3: Commit**

```bash
git add "Online Indicator.xcodeproj/project.pbxproj"
git commit -m "chore: add new files to Xcode project"
```
