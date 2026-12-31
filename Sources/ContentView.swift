import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ContentView: View {
    @StateObject private var server = LocalHTTPServer()
    @State private var showingDocumentPicker = false
    @State private var selectedFileName: String?
    @State private var copied = false

    private var apkType: UTType {
        UTType(filenameExtension: "apk") ?? .data
    }

    var body: some View {
        TabView {
            NavigationView {
                Form {
                    Section("APK 文件") {
                        if let selectedFileName {
                            Label(selectedFileName, systemImage: "doc.zipper")
                                .lineLimit(2)
                        } else {
                            Text("还没有选择 APK 文件")
                                .foregroundColor(.secondary)
                        }

                        Button {
                            showingDocumentPicker = true
                        } label: {
                            Text("选择 APK 文件")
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
                            Text(url)
                                .font(.footnote)
                                .textSelection(.enabled)

                            Button {
                                UIPasteboard.general.string = url
                                copied = true
                            } label: {
                                Label(copied ? "已复制链接" : "复制下载链接", systemImage: "doc.on.doc")
                            }
                        }

                        Button(server.isRunning ? "停止服务" : "启动下载服务") {
                            if server.isRunning {
                                server.stop()
                            } else {
                                server.start()
                            }
                        }
                        .disabled(server.fileURL == nil)
                    }

                    Section("使用说明") {
                        Text("1. 让 iPhone 和车机连接同一个 Wi-Fi 或手机热点。")
                        Text("2. 在本页面选择文件，再启动下载服务。")
                        Text("3. 在车机浏览器中打开上方链接下载。")
                        Text("4. 下载期间请保持本应用在前台运行。")
                    }

                    Section("请求日志") {
                        if server.logs.isEmpty {
                            Text("暂无请求记录")
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(Array(server.logs.enumerated()), id: \.offset) { entry in
                                Text(entry.element)
                                    .font(.footnote)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                .navigationTitle("Buick Link")
            }
            .tabItem {
                Label("文件传输", systemImage: "arrow.up.arrow.down")
            }

            DashboardView()
                .tabItem {
                    Label("仪表主题", systemImage: "gauge.with.dots.needle.67percent")
                }
        }
        // Attach the importer to the top-level view so the system presentation
        // is not hosted by the nested Form/NavigationView hierarchy.
        .sheet(isPresented: $showingDocumentPicker) {
            APKDocumentPicker { result in
                showingDocumentPicker = false
                switch result {
                case .success(let url):
                    do {
                        guard url.pathExtension.lowercased() == "apk" else {
                            throw NSError(domain: "BuickLink", code: 1,
                                          userInfo: [NSLocalizedDescriptionKey: "请选择 .apk 文件"])
                        }
                        let destination = FileManager.default.temporaryDirectory
                            .appendingPathComponent(UUID().uuidString + "-" + url.lastPathComponent)
                        if FileManager.default.fileExists(atPath: destination.path) {
                            try FileManager.default.removeItem(at: destination)
                        }
                        try FileManager.default.copyItem(at: url, to: destination)
                        server.setFile(destination)
                        selectedFileName = url.lastPathComponent
                        copied = false
                        server.status = "已选择文件，等待启动服务"
                    } catch {
                        server.status = "文件读取失败：\\(error.localizedDescription)"
                    }
                case .failure(let error):
                    server.status = "选择文件失败：\\(error.localizedDescription)"
                }
            }
        }
        .onDisappear {
            server.stop()
        }
    }
}


private struct APKDocumentPicker: UIViewControllerRepresentable {
    let completion: (Result<URL, Error>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let apkType = UTType(filenameExtension: "apk") ?? .data
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [apkType], asCopy: true)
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
