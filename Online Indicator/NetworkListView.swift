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
}
