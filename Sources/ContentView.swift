import SwiftUI
import UniformTypeIdentifiers
import UIKit
import CryptoKit

struct ContentView: View {
    @StateObject private var server = LocalHTTPServer()
    @State private var showingDocumentPicker = false
    @State private var selectedFileName: String?
    @State private var selectedFileSize = "—"
    @State private var selectedFileSHA256 = "—"
    @State private var copied = false

    var body: some View {
        TabView {
            NavigationView {
                Form {
                    Section("APK 文件") {
                        if let selectedFileName {
                            Label(selectedFileName, systemImage: "doc.zipper")
                                .lineLimit(2)
                            LabeledContent("文件大小", value: selectedFileSize)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("SHA-256").font(.caption).foregroundColor(.secondary)
                                Text(selectedFileSHA256)
                                    .font(.system(.caption2, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                        } else {
                            Text("还没有选择 APK 文件")
                                .foregroundColor(.secondary)
                        }

                        Button {
                            showingDocumentPicker = true
                        } label: {
                            Label("选择 APK 文件", systemImage: "folder")
                        }
                    }

                    Section("局域网传输") {
                        HStack {
                            Text("服务状态")
                            Spacer()
                            Text(server.status)
                                .foregroundColor(server.isRunning ? .green : .secondary)
                        }

                        if let url = server.downloadURL {
                            Text(url).font(.footnote).textSelection(.enabled)
                            Button {
                                UIPasteboard.general.string = url
                                copied = true
                            } label: {
                                Label(copied ? "已复制链接" : "复制下载链接", systemImage: "doc.on.doc")
                            }
                        }

                        Button(server.isRunning ? "停止服务" : "启动下载服务") {
                            if server.isRunning { server.stop() } else { server.start() }
                            copied = false
                        }
                        .disabled(server.fileURL == nil && !server.isRunning)
                    }

                    Section("使用说明") {
                        Text("1. 让 iPhone 和车机连接同一个 Wi-Fi 或手机热点。")
                        Text("2. 选择 APK 文件，再启动下载服务。")
                        Text("3. 在车机浏览器中打开上方链接下载。")
                        Text("4. 下载期间请保持本应用在前台运行。")
                    }

                    Section("请求日志") {
                        if server.logs.isEmpty {
                            Text("暂无请求记录").foregroundColor(.secondary)
                        } else {
                            ForEach(Array(server.logs.enumerated()), id: \.offset) { entry in
                                Text(entry.element).font(.footnote).textSelection(.enabled)
                            }
                        }
                    }
                }
                .navigationTitle("Buick Link")
            }
            .tabItem { Label("文件传输", systemImage: "arrow.up.arrow.down") }

            CarConnectionView(apkURL: server.fileURL)
                .tabItem { Label("车机连接", systemImage: "car.side.wifi") }

            DashboardView()
                .tabItem { Label("仪表主题", systemImage: "gauge.with.dots.needle.67percent") }
        }
        .sheet(isPresented: $showingDocumentPicker) {
            APKDocumentPicker { result in
                switch result {
                case .success(let url):
                    guard url.pathExtension.lowercased() == "apk" else {
                        server.status = "请选择 .apk 文件"
                        return
                    }
                    do {
                        let destination = FileManager.default.temporaryDirectory
                            .appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
                        try FileManager.default.copyItem(at: url, to: destination)
                        server.setFile(destination)
                        selectedFileName = url.lastPathComponent
                        let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
                        let bytes = (attributes[.size] as? NSNumber)?.int64Value ?? 0
                        selectedFileSize = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                        selectedFileSHA256 = Self.sha256(of: destination)
                        copied = false
                        server.status = "已选择文件，等待启动服务"
                    } catch {
                        server.status = "文件读取失败：\(error.localizedDescription)"
                    }
                case .failure(let error):
                    if (error as NSError).code != NSUserCancelledError {
                        server.status = "选择文件失败：\(error.localizedDescription)"
                    }
                }
            }
        }
        .onDisappear { server.stop() }
    }

    private static func sha256(of url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "无法读取文件" }
        defer { try? handle.close() }
        var hasher = SHA256()
        do {
            while true {
                let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
                if chunk.isEmpty { break }
                hasher.update(data: chunk)
            }
            return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        } catch {
            return "计算失败"
        }
    }
}

private struct APKDocumentPicker: UIViewControllerRepresentable {
    let completion: (Result<URL, Error>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Present the native Files picker for general data, then validate .apk.
        // This avoids relying on iOS having a registered APK-specific UTType.
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completion: (Result<URL, Error>) -> Void
        init(completion: @escaping (Result<URL, Error>) -> Void) { self.completion = completion }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            completion(.success(url))
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            completion(.failure(NSError(domain: "BuickLink", code: NSUserCancelledError,
                                         userInfo: [NSLocalizedDescriptionKey: "已取消选择"])))
        }
    }
}
