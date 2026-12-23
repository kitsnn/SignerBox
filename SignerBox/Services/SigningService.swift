import Foundation
import ZIPFoundation
import Zsign

enum SigningError: LocalizedError {
    case payloadNotFound
    case appBundleNotFound
    case zsignFailed
    case certificateMissing

    var errorDescription: String? {
        switch self {
        case .payloadNotFound:
            return "ไม่พบโฟลเดอร์ Payload ภายในไฟล์ .ipa"
        case .appBundleNotFound:
            return "ไม่พบโฟลเดอร์ .app ภายใน Payload"
        case .zsignFailed:
            return "Zsign เซ็นแอปไม่สำเร็จ กรุณาตรวจสอบรหัสผ่าน .p12 และไฟล์ .mobileprovision ว่าจับคู่กันถูกต้อง"
        case .certificateMissing:
            return "ไม่พบไฟล์ใบรับรอง .p12 หรือ .mobileprovision ในเครื่อง"
        }
    }
}

enum SigningService {
    /// Unzips the .ipa, signs the .app bundle on-device with Zsign, and re-packages a signed .ipa.
    static func signIPA(
        sourceIPAURL: URL,
        p12URL: URL,
        provisionURL: URL,
        p12Password: String,
        certificate: CertificateItem,
        options: SigningOptions,
        outputIPAURL: URL,
        onStatus: @escaping @Sendable (String) -> Void
    ) async throws -> ParsedIPAMetadata {
        try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            guard fm.fileExists(atPath: p12URL.path), fm.fileExists(atPath: provisionURL.path) else {
                throw SigningError.certificateMissing
            }

            let workDir = fm.temporaryDirectory.appendingPathComponent("SignerBox-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
            defer {
                try? fm.removeItem(at: workDir)
            }

            onStatus("กำลังแตกไฟล์ .ipa...")
            try fm.unzipItem(at: sourceIPAURL, to: workDir)

            let payloadDir = workDir.appendingPathComponent("Payload", isDirectory: true)
            guard fm.fileExists(atPath: payloadDir.path) else {
                throw SigningError.payloadNotFound
            }

            let payloadContents = try fm.contentsOfDirectory(
                at: payloadDir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
            guard let appBundleURL = payloadContents.first(where: { $0.pathExtension.lowercased() == "app" }) else {
                throw SigningError.appBundleNotFound
            }

            // Decide effective Bundle ID
            var targetBundleId = options.customBundleId.trimmingCharacters(in: .whitespacesAndNewlines)
            if targetBundleId.isEmpty && options.autoMatchProfileBundleId && !certificate.provision.isWildcard {
                targetBundleId = certificate.provision.allowedBundleId
            }

            let targetName = options.customName.trimmingCharacters(in: .whitespacesAndNewlines)
            let targetVersion = options.customVersion.trimmingCharacters(in: .whitespacesAndNewlines)

            onStatus("กำลังเซ็นลายเซ็นด้วย Zsign...")
            // Always provide a non-nil completion closure because zsign.mm invokes completionHandler unconditionally on sign path
            let signedOK = Zsign.sign(
                appPath: appBundleURL.path,
                provisionPath: provisionURL.path,
                p12Path: p12URL.path,
                p12Password: p12Password,
                entitlementsPath: "",
                customIdentifier: targetBundleId,
                customName: targetName,
                customVersion: targetVersion,
                adhoc: options.adhoc,
                removeProvision: options.removeProvision,
                completion: { _ in }
            )

            guard signedOK else {
                throw SigningError.zsignFailed
            }

            onStatus("กำลังบีบอัดเป็นไฟล์ .ipa ที่เซ็นแล้ว...")
            if fm.fileExists(atPath: outputIPAURL.path) {
                try fm.removeItem(at: outputIPAURL)
            }
            try fm.zipItem(at: payloadDir, to: outputIPAURL, shouldKeepParent: true, compressionMethod: .deflate)

            onStatus("กำลังตรวจสอบข้อมูลหลังเซ็น...")
            return try IPAParser.parse(ipaURL: outputIPAURL)
        }.value
    }

    /// Queries Apple's OCSP responder via Zsign to check whether the user's certificate is Active or Revoked.
    static func checkCertificateOCSP(
        provisionURL: URL,
        p12URL: URL,
        password: String
    ) async -> (OCSPStatus, Date?, String?) {
        await withCheckedContinuation { continuation in
            let lock = NSLock()
            var resumed = false

            DispatchQueue.global(qos: .userInitiated).async {
                Zsign.checkRevokage(
                    provisionPath: provisionURL.path,
                    p12Path: p12URL.path,
                    p12Password: password
                ) { rawStatus, expirationDate, errorMessage in
                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return }
                    resumed = true

                    let mapped: OCSPStatus
                    switch rawStatus {
                    case 0: mapped = .good
                    case 1: mapped = .revoked
                    default: mapped = .unknown
                    }
                    continuation.resume(returning: (mapped, expirationDate, errorMessage))
                }
            }
        }
    }
}
