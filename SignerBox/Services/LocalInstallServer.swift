import Combine
import Foundation
import Network
import UIKit

/// Lightweight on-device HTTP server using Apple Network.framework (`NWListener`).
/// Streams signed `.ipa` files directly from iOS flash storage over `127.0.0.1` with
/// HTTP `HEAD` and `Range` (`206 Partial Content`) support so `appstored`/`itunesstored`
/// can install apps directly on-device via Semi-Local `itms-services://` (like KSign / Feather).
final class LocalInstallServer: ObservableObject {
    enum Phase: Equatable {
        case idle
        case starting
        case ready
        case transferring
        case completed
        case failed(String)
    }

    @MainActor @Published var phase: Phase = .idle
    @MainActor @Published var statusText: String = "กำลังเตรียมเซิร์ฟเวอร์ในเครื่อง..."
    @MainActor @Published var progress: Double = 0
    @MainActor @Published var bytesSentTotal: Int64 = 0
    @MainActor @Published var fileSize: Int64 = 0
    @MainActor @Published var activePort: UInt16 = 0
    @MainActor @Published var requestCount: Int = 0

    private let queue = DispatchQueue(label: "com.signerbox.localserver", qos: .userInitiated)
    private var listener: NWListener?
    private var activeConnections: [ObjectIdentifier: NWConnection] = [:]
    private var servedFileURL: URL?
    private var servedFileSize: Int64 = 0
    private var servedRoutePath: String = "/app.ipa"
    private var bgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var isStopped = true

    deinit {
        stop()
    }

    /// Starts the local HTTP server serving `ipaURL` and returns the bound local port.
    func startServing(ipaURL: URL, routeFileName: String = "app.ipa") async throws -> UInt16 {
        stop()

        let attrs = try FileManager.default.attributesOfItem(atPath: ipaURL.path)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else {
            throw NSError(
                domain: "SignerBox",
                code: 2001,
                userInfo: [NSLocalizedDescriptionKey: "ไฟล์ .ipa ว่างเปล่าหรือไม่สามารถอ่านขนาดได้"]
            )
        }

        servedFileURL = ipaURL
        servedFileSize = size
        servedRoutePath = "/\(routeFileName)"
        isStopped = false

        await MainActor.run {
            self.fileSize = size
            self.bytesSentTotal = 0
            self.progress = 0
            self.requestCount = 0
            self.phase = .starting
            self.statusText = "กำลังเปิดเซิร์ฟเวอร์ในเครื่อง..."
            UIApplication.shared.isIdleTimerDisabled = true
            self.beginBackgroundKeepAlive()
        }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true

        let newListener = try NWListener(using: params)
        self.listener = newListener

        return try await withCheckedThrowingContinuation { continuation in
            let lock = NSLock()
            var resumed = false

            newListener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    let boundPort = newListener.port?.rawValue ?? 0
                    lock.lock()
                    let shouldResume = !resumed
                    resumed = true
                    lock.unlock()

                    if boundPort > 0 {
                        Task { @MainActor in
                            self.activePort = boundPort
                            self.phase = .ready
                            self.statusText = "พร้อมติดตั้งแล้ว — กด 'ติดตั้ง (Install)' บนหน้าต่างที่เด้งขึ้น"
                        }
                        if shouldResume {
                            continuation.resume(returning: boundPort)
                        }
                    } else if shouldResume {
                        continuation.resume(throwing: NSError(
                            domain: "SignerBox",
                            code: 2002,
                            userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถจองพอร์ต Local Server ได้"]
                        ))
                    }

                case .failed(let error):
                    lock.lock()
                    let shouldResume = !resumed
                    resumed = true
                    lock.unlock()

                    Task { @MainActor in
                        self.phase = .failed("เซิร์ฟเวอร์ในเครื่องขัดข้อง: \(error.localizedDescription)")
                        self.statusText = "เซิร์ฟเวอร์ในเครื่องขัดข้อง"
                    }
                    if shouldResume {
                        continuation.resume(throwing: error)
                    }

                case .cancelled:
                    lock.lock()
                    let shouldResume = !resumed
                    resumed = true
                    lock.unlock()
                    if shouldResume {
                        continuation.resume(throwing: CancellationError())
                    }

                default:
                    break
                }
            }

            newListener.newConnectionHandler = { [weak self] conn in
                self?.handleNewConnection(conn)
            }

            newListener.start(queue: self.queue)
        }
    }

    func stop() {
        isStopped = true
        let currentListener = listener
        listener = nil
        queue.async { [weak self] in
            currentListener?.cancel()
            guard let self else { return }
            for (_, conn) in self.activeConnections {
                conn.cancel()
            }
            self.activeConnections.removeAll()
        }
        let taskToEnd = bgTaskId
        bgTaskId = .invalid
        Task { @MainActor in
            UIApplication.shared.isIdleTimerDisabled = false
            if taskToEnd != .invalid {
                UIApplication.shared.endBackgroundTask(taskToEnd)
            }
        }
    }

    @MainActor
    private func beginBackgroundKeepAlive() {
        endBackgroundKeepAlive()
        bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "SignerBoxLocalInstall") { [weak self] in
            Task { @MainActor in
                self?.endBackgroundKeepAlive()
            }
        }
    }

    @MainActor
    private func endBackgroundKeepAlive() {
        if bgTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskId)
            bgTaskId = .invalid
        }
    }

    /// Builds the `itms-services://` URL using a Semi-Local HTTPS `genPlist` endpoint
    /// whose generated `manifest.plist` points back to `http://127.0.0.1:<port>/...`.
    static func buildSemiLocalInstallURL(
        ipa: IPAItem,
        port: UInt16,
        routeFileName: String,
        plistEndpointBase: String,
        hostAddress: String = "127.0.0.1"
    ) -> URL? {
        let endpoint = plistEndpointBase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: endpoint) else { return nil }
        guard components.scheme?.lowercased() == "https" else { return nil }

        let fetchURL = "http://\(hostAddress):\(port)/\(routeFileName)"
        components.queryItems = [
            URLQueryItem(name: "bundleid", value: ipa.bundleId),
            URLQueryItem(name: "name", value: ipa.name),
            URLQueryItem(name: "version", value: ipa.version),
            URLQueryItem(name: "fetchurl", value: fetchURL)
        ]

        guard let plistURLString = components.url?.absoluteString else { return nil }

        // Strict RFC 3986 unreserved character set so &, =, ?, :, / inside plistURL are percent-encoded
        let rfc3986Unreserved = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
        )
        guard let encodedPlist = plistURLString.addingPercentEncoding(withAllowedCharacters: rfc3986Unreserved) else {
            return nil
        }
        return URL(string: "itms-services://?action=download-manifest&url=\(encodedPlist)")
    }

    // MARK: - HTTP Connection Handling

    private func handleNewConnection(_ conn: NWConnection) {
        let key = ObjectIdentifier(conn)
        activeConnections[key] = conn

        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.activeConnections.removeValue(forKey: key)
            default:
                break
            }
        }

        conn.start(queue: queue)
        receiveHTTPRequestHeaders(on: conn, buffer: Data())
    }

    private func receiveHTTPRequestHeaders(on conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if error != nil {
                conn.cancel()
                return
            }

            var accumulated = buffer
            if let data {
                accumulated.append(data)
            }

            let separator = Data([0x0d, 0x0a, 0x0d, 0x0a]) // \r\n\r\n
            if let headerEnd = accumulated.range(of: separator) {
                let headerData = accumulated.subdata(in: 0..<headerEnd.lowerBound)
                self.processHTTPRequest(headerData: headerData, on: conn)
                return
            }

            if isComplete || accumulated.count > 64 * 1024 {
                self.sendSimpleResponse(status: "400 Bad Request", body: "Bad Request", on: conn)
                return
            }

            self.receiveHTTPRequestHeaders(on: conn, buffer: accumulated)
        }
    }

    private func processHTTPRequest(headerData: Data, on conn: NWConnection) {
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            sendSimpleResponse(status: "400 Bad Request", body: "Bad Request", on: conn)
            return
        }

        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            sendSimpleResponse(status: "400 Bad Request", body: "Bad Request", on: conn)
            return
        }

        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendSimpleResponse(status: "400 Bad Request", body: "Bad Request", on: conn)
            return
        }

        let method = String(parts[0]).uppercased()
        let rawPath = String(parts[1])
        let cleanPath = rawPath.split(separator: "?").first.map(String.init) ?? rawPath

        if cleanPath == "/ping" {
            sendSimpleResponse(status: "200 OK", body: "ok", on: conn)
            return
        }

        guard cleanPath == servedRoutePath || cleanPath.hasSuffix(".ipa"),
              let fileURL = servedFileURL,
              servedFileSize > 0 else {
            sendSimpleResponse(status: "404 Not Found", body: "Not Found", on: conn)
            return
        }

        // Parse optional Range header (e.g., "Range: bytes=0-65535" or "Range: bytes=1024-")
        var rangeHeader: String?
        for line in lines.dropFirst() {
            if let colonIdx = line.firstIndex(of: ":") {
                let name = line[..<colonIdx].trimmingCharacters(in: .whitespaces).lowercased()
                if name == "range" {
                    rangeHeader = line[line.index(after: colonIdx)...].trimmingCharacters(in: .whitespaces)
                    break
                }
            }
        }

        Task { @MainActor in
            self.requestCount += 1
        }

        let totalSize = servedFileSize
        var startByte: Int64 = 0
        var endByte: Int64 = totalSize - 1
        var isPartial = false

        if let rangeHeader, rangeHeader.lowercased().hasPrefix("bytes=") {
            let spec = String(rangeHeader.dropFirst("bytes=".count))
                .split(separator: ",").first.map(String.init) ?? ""
            let bounds = spec.split(separator: "-", omittingEmptySubsequences: false)
            if bounds.count == 2 {
                let startStr = bounds[0].trimmingCharacters(in: .whitespaces)
                let endStr = bounds[1].trimmingCharacters(in: .whitespaces)

                if startStr.isEmpty, let suffixLen = Int64(endStr), suffixLen > 0 {
                    startByte = max(0, totalSize - suffixLen)
                    endByte = totalSize - 1
                    isPartial = true
                } else if let s = Int64(startStr) {
                    startByte = s
                    if let e = Int64(endStr) {
                        endByte = min(e, totalSize - 1)
                    } else {
                        endByte = totalSize - 1
                    }
                    isPartial = true
                }
            }
        }

        guard startByte >= 0, startByte <= endByte, endByte < totalSize else {
            let resp = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(totalSize)\r\nConnection: close\r\n\r\n"
            sendAndClose(Data(resp.utf8), on: conn)
            return
        }

        let contentLength = endByte - startByte + 1
        var responseHeaders = isPartial
            ? "HTTP/1.1 206 Partial Content\r\n"
            : "HTTP/1.1 200 OK\r\n"
        responseHeaders += "Content-Type: application/octet-stream\r\n"
        responseHeaders += "Accept-Ranges: bytes\r\n"
        responseHeaders += "Content-Length: \(contentLength)\r\n"
        if isPartial {
            responseHeaders += "Content-Range: bytes \(startByte)-\(endByte)/\(totalSize)\r\n"
        }
        responseHeaders += "Connection: close\r\n\r\n"

        let headerBytes = Data(responseHeaders.utf8)

        if method == "HEAD" {
            sendAndClose(headerBytes, on: conn)
            return
        }

        guard method == "GET" else {
            sendSimpleResponse(status: "405 Method Not Allowed", body: "Method Not Allowed", on: conn)
            return
        }

        // Open FileHandle and stream response headers followed by file chunks with backpressure
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: fileURL)
            try handle.seek(toOffset: UInt64(startByte))
        } catch {
            sendSimpleResponse(status: "500 Internal Server Error", body: "Read Error", on: conn)
            return
        }

        Task { @MainActor in
            if self.phase != .completed {
                self.phase = .transferring
                self.statusText = "กำลังส่งไฟล์ .ipa เข้า iOS..."
            }
        }

        conn.send(content: headerBytes, completion: .contentProcessed { [weak self] err in
            guard let self else {
                try? handle.close()
                conn.cancel()
                return
            }
            if err != nil {
                try? handle.close()
                conn.cancel()
                return
            }
            self.streamNextChunk(
                handle: handle,
                remaining: contentLength,
                endByte: endByte,
                totalSize: totalSize,
                on: conn
            )
        })
    }

    private func streamNextChunk(
        handle: FileHandle,
        remaining: Int64,
        endByte: Int64,
        totalSize: Int64,
        on conn: NWConnection
    ) {
        if isStopped || remaining <= 0 {
            try? handle.close()
            conn.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                conn.cancel()
            })

            if remaining <= 0 && endByte >= totalSize - 1 {
                Task { @MainActor in
                    self.progress = 1.0
                    self.bytesSentTotal = totalSize
                    self.phase = .completed
                    self.statusText = "ส่งไฟล์ครบ 100% แล้ว! แอปกำลังติดตั้งลงหน้าจอโฮม"
                }
            }
            return
        }

        let chunkSize = Int(min(Int64(256 * 1024), remaining))
        let chunkData: Data
        do {
            chunkData = try handle.read(upToCount: chunkSize) ?? Data()
        } catch {
            try? handle.close()
            conn.cancel()
            return
        }

        if chunkData.isEmpty {
            try? handle.close()
            conn.cancel()
            return
        }

        let chunkLen = Int64(chunkData.count)
        let nextRemaining = remaining - chunkLen
        let currentOffset = (endByte + 1) - nextRemaining

        conn.send(content: chunkData, completion: .contentProcessed { [weak self] err in
            guard let self else {
                try? handle.close()
                conn.cancel()
                return
            }
            if err != nil {
                try? handle.close()
                conn.cancel()
                return
            }

            Task { @MainActor in
                let clamped = min(max(self.bytesSentTotal, currentOffset), totalSize)
                self.bytesSentTotal = clamped
                self.progress = totalSize > 0 ? min(1.0, Double(clamped) / Double(totalSize)) : 0
                let pct = Int(self.progress * 100)
                if self.phase != .completed {
                    self.statusText = "กำลังส่งไฟล์เข้า iOS... \(pct)%"
                }
            }

            self.streamNextChunk(
                handle: handle,
                remaining: nextRemaining,
                endByte: endByte,
                totalSize: totalSize,
                on: conn
            )
        })
    }

    private func sendSimpleResponse(status: String, body: String, on conn: NWConnection) {
        let bodyData = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        var full = Data(header.utf8)
        full.append(bodyData)
        sendAndClose(full, on: conn)
    }

    private func sendAndClose(_ data: Data, on conn: NWConnection) {
        conn.send(content: data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}
