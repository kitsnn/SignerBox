import Foundation

struct OTAUploadResult {
    let itmsURL: URL
    let installPageURL: URL
}

enum OTAUploadError: LocalizedError {
    case invalidServerURL
    case nonHTTPSServer
    case uploadFailed(String)
    case invalidServerResponse

    var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return "กรุณาตั้งค่า URL ของเซิร์ฟเวอร์ OTA (HTTPS) ในหน้าตั้งค่าก่อนครับ"
        case .nonHTTPSServer:
            return "เซิร์ฟเวอร์ OTA ต้องเป็น https:// เท่านั้น iOS จึงจะยอมติดตั้ง"
        case .uploadFailed(let msg):
            return "อัปโหลดไปยังเซิร์ฟเวอร์ OTA ไม่สำเร็จ: \(msg)"
        case .invalidServerResponse:
            return "เซิร์ฟเวอร์ตอบกลับไม่ถูกต้อง (ตรวจสอบว่าเซิร์ฟเวอร์เปิดอยู่และอนุญาตการอัปโหลดจากภายนอก)"
        }
    }
}

private struct OTAUploadAPIResponse: Decodable {
    struct AppPayload: Decodable {
        let itmsUrl: String
        let installPageUrl: String
    }
    let app: AppPayload?
    let error: String?
}

enum OTAUploadService {
    /// Streams a signed .ipa via multipart/form-data to an HTTPS OTA server (compatible with ipa-ota-installer).
    static func uploadAndGetInstallURL(
        ipaURL: URL,
        displayName: String,
        serverBaseURLString: String
    ) async throws -> OTAUploadResult {
        let trimmed = serverBaseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let baseURL = URL(string: trimmed), let scheme = baseURL.scheme?.lowercased() else {
            throw OTAUploadError.invalidServerURL
        }
        guard scheme == "https" else {
            throw OTAUploadError.nonHTTPSServer
        }

        let endpoint = baseURL.appendingPathComponent("api/upload")
        let boundary = "Boundary-\(UUID().uuidString)"

        // Write multipart body to a temporary file so large .ipa files stream without high RAM usage
        let bodyFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ota-upload-\(UUID().uuidString).body")
        defer { try? FileManager.default.removeItem(at: bodyFileURL) }

        try buildMultipartBodyFile(
            to: bodyFileURL,
            ipaURL: ipaURL,
            displayName: displayName,
            boundary: boundary
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 600

        let (data, response) = try await URLSession.shared.upload(for: request, fromFile: bodyFileURL)
        guard let http = response as? HTTPURLResponse else {
            throw OTAUploadError.invalidServerResponse
        }

        let decoded = try? JSONDecoder().decode(OTAUploadAPIResponse.self, from: data)
        if !(200...299).contains(http.statusCode) {
            let reason = decoded?.error ?? "HTTP \(http.statusCode)"
            throw OTAUploadError.uploadFailed(reason)
        }

        guard let app = decoded?.app,
              let itmsURL = URL(string: app.itmsUrl),
              let pageURL = URL(string: app.installPageUrl) else {
            throw OTAUploadError.invalidServerResponse
        }

        return OTAUploadResult(itmsURL: itmsURL, installPageURL: pageURL)
    }

    private static func buildMultipartBodyFile(
        to destURL: URL,
        ipaURL: URL,
        displayName: String,
        boundary: String
    ) throws {
        FileManager.default.createFile(atPath: destURL.path, contents: nil)
        let outHandle = try FileHandle(forWritingTo: destURL)
        defer { try? outHandle.close() }

        func writeString(_ str: String) throws {
            if let d = str.data(using: .utf8) {
                try outHandle.write(contentsOf: d)
            }
        }

        // Field: displayName
        try writeString("--\(boundary)\r\n")
        try writeString("Content-Disposition: form-data; name=\"displayName\"\r\n\r\n")
        try writeString("\(displayName)\r\n")

        // Field: ipa file
        let safeName = ipaURL.lastPathComponent.replacingOccurrences(of: "\"", with: "")
        try writeString("--\(boundary)\r\n")
        try writeString("Content-Disposition: form-data; name=\"ipa\"; filename=\"\(safeName)\"\r\n")
        try writeString("Content-Type: application/octet-stream\r\n\r\n")

        let inHandle = try FileHandle(forReadingFrom: ipaURL)
        defer { try? inHandle.close() }

        let chunkSize = 512 * 1024
        while true {
            let chunk = try inHandle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { break }
            try outHandle.write(contentsOf: chunk)
        }

        try writeString("\r\n--\(boundary)--\r\n")
    }
}
