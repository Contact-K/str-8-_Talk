import Foundation
import CoreBluetooth
import Network

@MainActor
final class PermissionManager: NSObject {
    static let shared = PermissionManager()

    private var bluetoothManager: CBCentralManager?
    private var localNetworkBrowser: NWBrowser?
    private var hasRequestedLocalNetwork = false

    private override init() {
        super.init()
    }

    func requestRequiredPermissions() {
        requestLocalNetworkPermissionIfNeeded()
        requestBluetoothPermissionIfNeeded()
    }

    private func requestLocalNetworkPermissionIfNeeded() {
        guard !hasRequestedLocalNetwork else { return }
        hasRequestedLocalNetwork = true

        
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true

        let browser = NWBrowser(
            for: .bonjour(type: "_kairanban-p2p._tcp", domain: nil),
            using: parameters
        )

        browser.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                Task { @MainActor [weak self] in
                    self?.stopLocalNetworkBrowser()
                }
            default:
                break
            }
        }

        browser.start(queue: .main)
        localNetworkBrowser = browser

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.stopLocalNetworkBrowser()
        }
    }

    private func stopLocalNetworkBrowser() {
        localNetworkBrowser?.cancel()
        localNetworkBrowser = nil
    }

    private func requestBluetoothPermissionIfNeeded() {
        guard bluetoothManager == nil else { return }
        bluetoothManager = CBCentralManager(delegate: self, queue: .main)
    }
}

extension PermissionManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        // Holding onto the manager keeps the authorization prompt alive until the state resolves.
        bluetoothManager = central

        if central.state == .poweredOn {
            stopLocalNetworkBrowser()
        }
    }
}
