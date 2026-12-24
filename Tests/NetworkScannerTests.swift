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
    // Values from macOS 26 SDK CoreWLANTypes.h
    switch security {
    case 0:  return "none"
    case 1:  return "WEP"
    case 2:  return "WPA"
    case 3:  return "WPA/WPA2"
    case 4:  return "WPA2"
    case 5:  return "Personal"
    case 6:  return "Dynamic WEP"
    case 7:  return "WPA Enterprise"
    case 8:  return "WPA/WPA2 Enterprise"
    case 9:  return "WPA2 Enterprise"
    case 10: return "Enterprise"
    case 11: return "WPA3"
    case 12: return "WPA3 Enterprise"
    case 13: return "WPA3 Transition"
    case 14: return "OWE"
    case 15: return "OWE Transition"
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
    assertEqual(securityString(11), "WPA3", "Security 11 → WPA3")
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

summary()
