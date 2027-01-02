import SwiftUI

struct CarConnectionView: View {
    @StateObject private var discovery = ADBServiceDiscovery()

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .foregroundColor(.blue)
                        Text(discovery.status)
                            .font(.subheadline)
                    }
                    Button {
                        discovery.start()
                    } label: {
                        Label("扫描车机 ADB 服务", systemImage: "magnifyingglass")
                    }
                    Button(role: .cancel) {
                        discovery.stop()
                    } label: {
                        Label("停止扫描", systemImage: "stop.circle")
                    }
                } footer: {
                    Text("请先让 iPhone 与车机连接同一个 Wi-Fi 或手机热点，并在车机端打开无线调试/配对界面。")
                }

                Section("发现的服务") {
                    if discovery.services.isEmpty {
                        Text("暂未发现服务。部分车机不会广播标准 ADB mDNS 服务。")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(discovery.services) { service in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(service.displayName)
                                    .font(.headline)
                                Text(service.serviceType)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text(service.endpoint)
                                    .font(.caption2.monospaced())
                                    .textSelection(.enabled)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section("当前能力边界") {
                    Label("已实现：扫描标准 ADB TLS 配对/连接服务", systemImage: "checkmark.circle")
                        .foregroundColor(.green)
                    Label("未实现：SPAKE2+ 配对握手及 ADB TLS 会话", systemImage: "clock")
                        .foregroundColor(.orange)
                    Label("未实现：车机 Shell 命令与仪表控制", systemImage: "clock")
                        .foregroundColor(.orange)
                    Text("发现服务不代表已经配对或获得车机控制权限。下一步需要移植并验证 ADB 配对协议，不能仅凭端口开放就执行命令。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("车机连接")
            .onAppear { discovery.start() }
            .onDisappear { discovery.stop() }
        }
    }
}
