import Foundation
import Combine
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

final class NetworkScanner: ObservableObject {
    static let shared = NetworkScanner()

    private let queue = DispatchQueue(label: "com.bornexplorer.OnlineIndicator.networkscan", qos: .utility)
    @Published private(set) var networks: [CWNetworkInfo] = []
    @Published private(set) var networkMap: [String: CWNetwork] = [:]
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

        guard !isScanning else { return }

        DispatchQueue.main.async { [weak self] in
            self?.isScanning = true
            self?.scanError = nil
        }

        queue.async { [weak self] in
            guard let self else { return }
            do {
                let results = try iface.scanForNetworks(withName: nil, includeHidden: false)
                let currentSSID = iface.ssid() ?? ""

                let mapped: [CWNetworkInfo] = results.compactMap { network -> CWNetworkInfo? in
                    guard let ssid = network.ssid, !ssid.isEmpty else { return nil }
                    return CWNetworkInfo(
                        ssid: ssid,
                        bssid: network.bssid,
                        rssi: network.rssiValue,
                        security: Self.networkSecurityString(network),
                        isCurrentNetwork: ssid == currentSSID
                    )
                }

                let sorted = mapped.sorted { a, b in
                    if a.isCurrentNetwork != b.isCurrentNetwork { return a.isCurrentNetwork }
                    return a.rssi > b.rssi
                }

                var newMap: [String: CWNetwork] = [:]
                for network in results {
                    if let ssid = network.ssid, !ssid.isEmpty {
                        newMap[ssid] = network
                    }
                }

                DispatchQueue.main.async {
                    self.networks = sorted
                    self.networkMap = newMap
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
        networkMap[ssid]
    }

    // MARK: - Static helpers

    static func networkSecurityString(_ network: CWNetwork) -> String {
        let checks: [(CWSecurity, String)] = [
            (.wpa3Enterprise, "WPA3 Enterprise"),
            (.wpa3Personal, "WPA3"),
            (.wpa3Transition, "WPA3 Transition"),
            (.wpa2Enterprise, "WPA2 Enterprise"),
            (.enterprise, "Enterprise"),
            (.wpa2Personal, "WPA2"),
            (.personal, "Personal"),
            (.wpaEnterprise, "WPA Enterprise"),
            (.wpaEnterpriseMixed, "WPA/WPA2 Enterprise"),
            (.wpaPersonal, "WPA"),
            (.wpaPersonalMixed, "WPA/WPA2"),
            (.oweTransition, "OWE Transition"),
            (.OWE, "OWE"),
            (.dynamicWEP, "Dynamic WEP"),
            (.WEP, "WEP"),
            (.none, "none"),
        ]
        for (sec, label) in checks {
            if network.supportsSecurity(sec) {
                return label
            }
        }
        return "unknown"
    }

    static func signalBars(rssi: Int) -> Int {
        if rssi >= -60 { return 4 }
        if rssi >= -70 { return 3 }
        if rssi >= -80 { return 2 }
        if rssi >= -90 { return 1 }
        return 0
    }
}
