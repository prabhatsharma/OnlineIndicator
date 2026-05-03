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

                var newMap: [String: CWNetwork] = [:]
                for network in results ?? [] {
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
