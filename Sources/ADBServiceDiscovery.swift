import Foundation
import Network
import Combine

struct DiscoveredADBService: Identifiable, Hashable {
    let id: String
    let displayName: String
    let serviceType: String
    let endpoint: String
}

final class ADBServiceDiscovery: ObservableObject {
    @Published private(set) var services: [DiscoveredADBService] = []
    @Published private(set) var status = "尚未扫描"

    private var pairingBrowser: NWBrowser?
    private var connectBrowser: NWBrowser?
    private var legacyBrowser: NWBrowser?
    private let queue = DispatchQueue(label: "com.buicklink.adb-discovery", qos: .userInitiated)

    func start() {
        stop(clearStatus: false)
        services = []
        status = "正在扫描同一局域网中的 ADB 服务…"

        let pairing = NWBrowser(
            for: .bonjour(type: "_adb-tls-pairing._tcp", domain: nil),
            using: .tcp
        )
        let connect = NWBrowser(
            for: .bonjour(type: "_adb-tls-connect._tcp", domain: nil),
            using: .tcp
        )
        let legacy = NWBrowser(
            for: .bonjour(type: "_adb._tcp", domain: nil),
            using: .tcp
        )

        pairing.browseResultsChangedHandler = { [weak self] results, _ in
            self?.update(results: results, type: "ADB 配对服务")
        }
        connect.browseResultsChangedHandler = { [weak self] results, _ in
            self?.update(results: results, type: "ADB TLS 连接服务")
        }
        legacy.browseResultsChangedHandler = { [weak self] results, _ in
            self?.update(results: results, type: "ADB 传统 TCP 服务")
        }

        pairing.stateUpdateHandler = { [weak self] state in
            self?.handle(state: state)
        }
        connect.stateUpdateHandler = { [weak self] state in
            self?.handle(state: state)
        }
        legacy.stateUpdateHandler = { [weak self] state in
            self?.handle(state: state)
        }

        pairingBrowser = pairing
        connectBrowser = connect
        legacyBrowser = legacy
        pairing.start(queue: queue)
        connect.start(queue: queue)
        legacy.start(queue: queue)
    }

    func stop(clearStatus: Bool = true) {
        pairingBrowser?.cancel()
        connectBrowser?.cancel()
        legacyBrowser?.cancel()
        pairingBrowser = nil
        connectBrowser = nil
        legacyBrowser = nil
        if clearStatus { status = "扫描已停止" }
    }

    private func update(results: Set<NWBrowser.Result>, type: String) {
        let mapped = results.map { result in
            let endpoint = result.endpoint
            let description = endpoint.debugDescription
            let name: String
            if case let .service(serviceName, _, _, _) = endpoint {
                name = serviceName
            } else {
                name = description
            }
            return DiscoveredADBService(
                id: type + "|" + description,
                displayName: name,
                serviceType: type,
                endpoint: description
            )
        }

        DispatchQueue.main.async {
            // Keep both browser result sets by merging with the current list.
            let retained = self.services.filter { $0.serviceType != type }
            self.services = (retained + mapped).sorted {
                if $0.serviceType == $1.serviceType {
                    return $0.displayName < $1.displayName
                }
                return $0.serviceType < $1.serviceType
            }
            self.status = self.services.isEmpty
                ? "扫描中，暂未发现 ADB 服务"
                : "发现 \(self.services.count) 个 ADB 服务"
        }
    }

    private func handle(state: NWBrowser.State) {
        DispatchQueue.main.async {
            if case .failed(let error) = state {
                self.status = "扫描失败：\(error.localizedDescription)"
            }
        }
    }

    deinit {
        pairingBrowser?.cancel()
        connectBrowser?.cancel()
        legacyBrowser?.cancel()
    }
}
