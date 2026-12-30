import Foundation
import Network
import Combine
import CryptoKit
import Darwin

final class LocalHTTPServer: ObservableObject {
    @Published private(set) var isRunning = false
    @Published var status = "未启动"
    @Published private(set) var downloadURL: String?
    @Published private(set) var logs: [String] = []

    private let queue = DispatchQueue(label: "com.buicklink.http")
    private let port = NWEndpoint.Port(rawValue: 8765)!
    private var listener: NWListener?
    private var token = UUID().uuidString.replacingOccurrences(of: "-", with: "")
    private var selectedFile: URL?

    var fileURL: URL? { selectedFile }

    func setFile(_ url: URL) {
        selectedFile = url
        if isRunning { stop() }
        status = "已选择文件，等待启动"
    }

    func start() {
        guard let file = selectedFile else {
            status = "请先选择 APK 文件"
            return
        }
        guard FileManager.default.fileExists(atPath: file.path) else {
            status = "文件不存在，请重新选择"
            return
        }

        token = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        do {
            let newListener = try NWListener(using: .tcp, on: port)
            newListener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            newListener.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    switch state {
                    case .ready:
                        guard let self else { return }
                        self.isRunning = true
                        let ip = self.localIPAddress() ?? "请查看手机 Wi-Fi 地址"
                        self.downloadURL = "http://\(ip):8765/download/\(self.token)"
                        self.status = "服务运行中"
                    case .failed(let error):
                        self?.isRunning = false
                        self?.status = "启动失败：\(error.localizedDescription)"
                    case .cancelled:
                        self?.isRunning = false
                        self?.downloadURL = nil
                        self?.status = "已停止"
                    default:
                        break
                    }
                }
            }
            listener = newListener
            newListener.start(queue: queue)
            status = "正在启动…"
        } catch {
            status = "启动失败：\(error.localizedDescription)"
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        downloadURL = nil
        status = "已停止"
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(connection, buffer: Data())
    }

    private func receiveRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var accumulated = buffer
            if let data { accumulated.append(data) }

            if let range = accumulated.range(of: Data("\r\n\r\n".utf8)) {
                let headerData = accumulated.subdata(in: 0..<range.lowerBound)
                guard let header = String(data: headerData, encoding: .utf8) else {
                    self.sendSimple(connection, status: "400 Bad Request", body: "Bad Request")
                    return
                }
                self.processRequest(header, connection: connection)
                return
            }

            if accumulated.count > 16_384 || isComplete || error != nil {
                self.sendSimple(connection, status: "400 Bad Request", body: "Bad Request")
                return
            }
            self.receiveRequest(connection, buffer: accumulated)
        }
    }

    private func processRequest(_ header: String, connection: NWConnection) {
        let lines = header.components(separatedBy: "\r\n")
        let requestParts = (lines.first ?? "").split(separator: " ")
        guard requestParts.count >= 2 else {
            sendSimple(connection, status: "400 Bad Request", body: "Bad Request")
            return
        }

        let method = String(requestParts[0]).uppercased()
        let path = String(requestParts[1])
        guard method == "GET" || method == "HEAD" else {
            sendSimple(connection, status: "405 Method Not Allowed", body: "Method Not Allowed", extra: "Allow: GET, HEAD\r\n")
            return
        }
        guard path == "/download/\(token)", let file = selectedFile else {
            sendSimple(connection, status: "404 Not Found", body: "Not Found")
            return
        }

        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            let rangeLine = lines.first { $0.lowercased().hasPrefix("range:") }
            var start: Int64 = 0
            var end = max(0, size - 1)
            var statusCode = "200 OK"

            if let rangeLine {
                let value = rangeLine.dropFirst("range:".count).trimmingCharacters(in: .whitespaces)
                guard let bounds = parseRange(value, size: size) else {
                    sendSimple(connection, status: "416 Range Not Satisfiable", body: "Invalid Range",
                               extra: "Content-Range: bytes */\(size)\r\n")
                    return
                }
                start = bounds.0
                end = bounds.1
                statusCode = "206 Partial Content"
            }

            let length = size == 0 ? 0 : end - start + 1
            let filename = file.lastPathComponent.replacingOccurrences(of: "\"", with: "_").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
            var response = "HTTP/1.1 \(statusCode)\r\n"
            response += "Content-Type: application/vnd.android.package-archive\r\n"
            response += "Content-Length: \(length)\r\n"
            response += "Content-Disposition: attachment; filename=\"\(filename)\"\r\n"
            response += "Accept-Ranges: bytes\r\n"
            response += "Connection: close\r\n"
            if statusCode.hasPrefix("206") {
                response += "Content-Range: bytes \(start)-\(end)/\(size)\r\n"
            }
            response += "\r\n"

            appendLog("\(method) \(statusCode) \(length) bytes")
            connection.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] error in
                guard let self, error == nil else { connection.cancel(); return }
                if method == "HEAD" || length == 0 {
                    connection.send(content: nil, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
                } else {
                    self.stream(file: file, connection: connection, offset: start, remaining: length)
                }
            })
        } catch {
            sendSimple(connection, status: "500 Internal Server Error", body: "File Error")
        }
    }

    private func parseRange(_ value: String, size: Int64) -> (Int64, Int64)? {
        guard size > 0, value.lowercased().hasPrefix("bytes=") else { return nil }
        let spec = String(value.dropFirst(6))
        guard !spec.contains(",") else { return nil }
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }

        if parts[0].isEmpty {
            guard let suffix = Int64(parts[1]), suffix > 0 else { return nil }
            return (max(0, size - suffix), size - 1)
        }
        guard let start = Int64(parts[0]), start >= 0, start < size else { return nil }
        let requestedEnd = parts[1].isEmpty ? size - 1 : (Int64(parts[1]) ?? -1)
        guard requestedEnd >= start else { return nil }
        return (start, min(requestedEnd, size - 1))
    }

    private func stream(file: URL, connection: NWConnection, offset: Int64, remaining: Int64) {
        guard remaining > 0 else {
            connection.send(content: nil, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        do {
            let handle = try FileHandle(forReadingFrom: file)
            try handle.seek(toOffset: UInt64(offset))
            defer { try? handle.close() }
            let chunk = try handle.read(upToCount: Int(min(65_536, remaining))) ?? Data()
            guard !chunk.isEmpty else {
                connection.cancel()
                return
            }
            connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
                guard let self, error == nil else { connection.cancel(); return }
                self.stream(file: file, connection: connection,
                            offset: offset + Int64(chunk.count),
                            remaining: remaining - Int64(chunk.count))
            })
        } catch {
            connection.cancel()
        }
    }

    private func sendSimple(_ connection: NWConnection, status: String, body: String, extra: String = "") {
        let data = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(data.count)\r\n\(extra)Connection: close\r\n\r\n"
        connection.send(content: Data(header.utf8) + data, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }

    private func appendLog(_ line: String) {
        DispatchQueue.main.async {
            self.logs.insert("\(Date().formatted(date: .omitted, time: .standard))  \(line)", at: 0)
            self.logs = Array(self.logs.prefix(30))
        }
    }

    private func localIPAddress() -> String? {
        var address: String?
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return nil }
        defer { freeifaddrs(interfaces) }

        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: interface.ifa_name)
            guard name == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            if result == 0 {
                address = String(cString: host)
                break
            }
        }
        return address
    }
}
