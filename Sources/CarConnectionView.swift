import SwiftUI
import ADBBridge

private struct ADBEndpoint: Decodable, Identifiable {
    let name: String
    let host: String
    let port: Int
    let kind: String

    var id: String { "\(kind)|\(host)|\(port)|\(name)" }
}

private struct ADBDiscoverySnapshot: Decodable {
    let status: String
    let pairing: [ADBEndpoint]
    let connections: [ADBEndpoint]
}

@MainActor
private final class CarConnectionModel: ObservableObject {
    private let bridge = ADBBridge()
    private var timer: Timer?

    @Published var status = "尚未扫描"
    @Published var pairing: [ADBEndpoint] = []
    @Published var connections: [ADBEndpoint] = []
    @Published var pairingCode = ""
    @Published var manualHost = ""
    @Published var manualPairPort = "37001"
    @Published var manualConnectPort = "37002"
    @Published var output = ""
    @Published var busy = false

    func start() {
        bridge.startDiscovery()
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        bridge.stopDiscovery()
    }

    func refresh() {
        let raw = bridge.discoverySnapshot()
        guard let data = raw.data(using: .utf8),
              let snapshot = try? JSONDecoder().decode(ADBDiscoverySnapshot.self, from: data) else {
            status = "读取发现结果失败"
            return
        }
        status = snapshot.status
        pairing = snapshot.pairing
        connections = snapshot.connections
    }

    func pairManual() {
        guard let endpoint = manualEndpoint(portText: manualPairPort, kind: "pairing") else { return }
        pair(endpoint)
    }

    func readManual() {
        guard let endpoint = manualEndpoint(portText: manualConnectPort, kind: "connection") else { return }
        readInfo(endpoint)
    }

    func manualConnectionEndpoint() -> ADBEndpoint? {
        manualEndpoint(portText: manualConnectPort, kind: "connection")
    }

    private func manualEndpoint(portText: String, kind: String) -> ADBEndpoint? {
        let host = manualHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else {
            output = "请填写笔记本连接 iPhone 热点时显示的 IP 地址。"
            return nil
        }
        guard let port = Int(portText), (1...65535).contains(port) else {
            output = "端口必须是 1 到 65535 之间的数字。"
            return nil
        }
        return ADBEndpoint(name: "Windows TCP 转发", host: host, port: port, kind: kind)
    }

    func pair(_ endpoint: ADBEndpoint) {
        let code = pairingCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.count == 6, code.allSatisfy(\.isNumber) else {
            output = "请输入车机配对窗口显示的 6 位数字配对码。"
            return
        }
        busy = true
        output = "正在与 \(endpoint.host):\(endpoint.port) 配对…"
        let bridge = self.bridge
        DispatchQueue.global(qos: .userInitiated).async {
            let result = bridge.pair(host: endpoint.host, port: Int32(endpoint.port), pairingCode: code)
            DispatchQueue.main.async {
                self.busy = false
                self.output = result
                self.refresh()
            }
        }
    }

    func readInfo(_ endpoint: ADBEndpoint) {
        busy = true
        output = "正在读取车机只读信息…"
        let bridge = self.bridge
        DispatchQueue.global(qos: .userInitiated).async {
            let result = bridge.readDeviceInfo(host: endpoint.host, port: Int32(endpoint.port))
            DispatchQueue.main.async {
                self.busy = false
                self.output = result
            }
        }
    }

    func install(_ endpoint: ADBEndpoint, apkURL: URL) {
        busy = true
        output = "正在通过 ADB 安装 \(apkURL.lastPathComponent)…"
        let bridge = self.bridge
        let path = apkURL.path
        DispatchQueue.global(qos: .userInitiated).async {
            let result = bridge.installSelectedApk(host: endpoint.host, port: Int32(endpoint.port), localPath: path)
            DispatchQueue.main.async {
                self.busy = false
                self.output = result
            }
        }
    }
}

struct CarConnectionView: View {
    let apkURL: URL?
    @StateObject private var model = CarConnectionModel()
    @State private var pendingInstall: ADBEndpoint?
    @State private var showingInstallConfirmation = false

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .foregroundColor(.blue)
                        Text(model.status)
                            .font(.subheadline)
                    }
                    Button {
                        model.start()
                    } label: {
                        Label("扫描车机 ADB 服务", systemImage: "magnifyingglass")
                    }
                    Button(role: .cancel) {
                        model.stop()
                    } label: {
                        Label("停止扫描", systemImage: "stop.circle")
                    }
                } footer: {
                    Text("让 iPhone 和车机连接同一个 Wi-Fi/热点，并在车机端打开无线调试。配对码需要在车机的“使用配对码配对设备”页面查看。")
                }

                Section("手动地址（电脑转发时使用）") {
                    TextField("笔记本连接 iPhone 热点的 IP", text: $model.manualHost)
                        .keyboardType(.numbersAndPunctuation)
                    TextField("配对转发端口", text: $model.manualPairPort)
                        .keyboardType(.numberPad)
                    TextField("连接转发端口", text: $model.manualConnectPort)
                        .keyboardType(.numberPad)
                    Button("手动配对") {
                        model.pairManual()
                    }
                    .disabled(model.busy)
                    Button("手动读取车机信息") {
                        model.readManual()
                    }
                    .disabled(model.busy)
                    if apkURL != nil {
                        Button("通过手动转发安装已选 APK") {
                            if let endpoint = model.manualConnectionEndpoint() {
                                pendingInstall = endpoint
                                showingInstallConfirmation = true
                            }
                        }
                        .disabled(model.busy)
                    }
                } footer: {
                    Text("如果 iPhone 通过个人热点连接笔记本、车机又连接笔记本的移动热点，mDNS 可能被 NAT 隔开。先在 Windows 网络桥里设置转发，再把笔记本的 iPhone 热点侧 IP 和转发端口填在这里。")
                }

                Section("待配对服务") {
                    TextField("输入车机显示的 6 位配对码", text: $model.pairingCode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                    if model.pairing.isEmpty {
                        Text("暂未发现配对服务。请先在车机打开无线调试配对页面。")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(model.pairing) { endpoint in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(endpoint.name).font(.headline)
                                Text("\(endpoint.host):\(endpoint.port)")
                                    .font(.caption.monospaced())
                                    .foregroundColor(.secondary)
                                Button("使用此配对端口") {
                                    model.pair(endpoint)
                                }
                                .disabled(model.busy)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section("已广播的 ADB 连接服务") {
                    if model.connections.isEmpty {
                        Text("暂未发现连接服务。配对成功后刷新扫描；连接端口可能与配对端口不同。")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(model.connections) { endpoint in
                            VStack(alignment: .leading, spacing: 7) {
                                Text(endpoint.name).font(.headline)
                                Text("\(endpoint.host):\(endpoint.port)")
                                    .font(.caption.monospaced())
                                    .foregroundColor(.secondary)
                                Button("读取车机信息") {
                                    model.readInfo(endpoint)
                                }
                                .disabled(model.busy)
                                if apkURL != nil {
                                    Button("通过 ADB 安装已选 APK") {
                                        pendingInstall = endpoint
                                        showingInstallConfirmation = true
                                    }
                                    .disabled(model.busy)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                if let apkURL {
                    Section("待安装文件") {
                        Label(apkURL.lastPathComponent, systemImage: "doc.zipper")
                            .lineLimit(2)
                        Text("只有在你确认后，才会通过已授权的 ADB 连接发送安装命令。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                Section("执行结果") {
                    if model.output.isEmpty {
                        Text("配对、读取车机信息或安装 APK 后，结果会显示在这里。")
                            .foregroundColor(.secondary)
                    } else {
                        Text(model.output)
                            .font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }

                Section("安全说明") {
                    Text("配对成功不代表仪表控制接口已经确认。当前先验证 ADB 授权、读取车机属性；不会自动执行系统修改或仪表控制命令。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("车机连接")
            .onAppear { model.start() }
            .onDisappear { model.stop() }
            .confirmationDialog(
                "确认在车机上安装已选择的 APK？",
                isPresented: $showingInstallConfirmation,
                titleVisibility: .visible
            ) {
                Button("确认安装") {
                    if let endpoint = pendingInstall, let apkURL {
                        model.install(endpoint, apkURL: apkURL)
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("安装会修改车机已安装应用列表。请确认这是你信任且有权安装的 APK。")
            }
        }
    }
}
