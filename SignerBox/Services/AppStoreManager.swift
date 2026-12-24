import Foundation
import SwiftUI
import UIKit

enum InstallMethod: String, Codable, CaseIterable, Identifiable {
    case semiLocal
    case externalOTA

    var id: String { rawValue }

    var thaiLabel: String {
        switch self {
        case .semiLocal: return "ติดตั้งในเครื่องทันที (Semi-Local แบบ KSign)"
        case .externalOTA: return "อัปโหลดผ่านเว็บ OTA ภายนอก"
        }
    }
}

private struct PersistedDatabase: Codable {
    var certificates: [CertificateItem]
    var importedIPAs: [IPAItem]
    var signedIPAs: [IPAItem]
    var selectedCertId: UUID?
}

@MainActor
final class AppStoreManager: ObservableObject {
    static let defaultPlistGeneratorURL = "https://api.palera.in/genPlist"

    @Published var certificates: [CertificateItem] = []
    @Published var importedIPAs: [IPAItem] = []
    @Published var signedIPAs: [IPAItem] = []
    @Published var selectedCertId: UUID?
    @Published var installMethod: InstallMethod {
        didSet {
            UserDefaults.standard.set(installMethod.rawValue, forKey: "signerbox.installMethod")
        }
    }
    @Published var plistGeneratorURL: String {
        didSet {
            UserDefaults.standard.set(plistGeneratorURL, forKey: "signerbox.plistGeneratorURL")
        }
    }
    @Published var otaServerURL: String {
        didSet {
            UserDefaults.standard.set(otaServerURL, forKey: "signerbox.otaServerURL")
        }
    }
    @Published var alertMessage: String?

    private let fm = FileManager.default
    private let baseDir: URL
    private let certsDir: URL
    private let importedDir: URL
    private let signedDir: URL
    private let iconsDir: URL
    private let dbURL: URL

    init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        baseDir = docs.appendingPathComponent("SignerBoxData", isDirectory: true)
        certsDir = baseDir.appendingPathComponent("Certificates", isDirectory: true)
        importedDir = baseDir.appendingPathComponent("ImportedIPAs", isDirectory: true)
        signedDir = baseDir.appendingPathComponent("SignedIPAs", isDirectory: true)
        iconsDir = baseDir.appendingPathComponent("Icons", isDirectory: true)
        dbURL = baseDir.appendingPathComponent("metadata.json")
        let savedMethod = UserDefaults.standard.string(forKey: "signerbox.installMethod") ?? ""
        installMethod = InstallMethod(rawValue: savedMethod) ?? .semiLocal
        let savedPlistURL = UserDefaults.standard.string(forKey: "signerbox.plistGeneratorURL") ?? ""
        plistGeneratorURL = savedPlistURL.isEmpty ? Self.defaultPlistGeneratorURL : savedPlistURL
        otaServerURL = UserDefaults.standard.string(forKey: "signerbox.otaServerURL") ?? ""

        ensureDirectories()
        loadDatabase()
    }

    private func ensureDirectories() {
        for dir in [baseDir, certsDir, importedDir, signedDir, iconsDir] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    private func loadDatabase() {
        guard let data = try? Data(contentsOf: dbURL),
              let db = try? JSONDecoder().decode(PersistedDatabase.self, from: data) else {
            return
        }
        certificates = db.certificates
        importedIPAs = db.importedIPAs
        signedIPAs = db.signedIPAs
        selectedCertId = db.selectedCertId ?? db.certificates.first?.id
    }

    private func saveDatabase() {
        ensureDirectories()
        let db = PersistedDatabase(
            certificates: certificates,
            importedIPAs: importedIPAs,
            signedIPAs: signedIPAs,
            selectedCertId: selectedCertId
        )
        if let data = try? JSONEncoder().encode(db) {
            try? data.write(to: dbURL, options: .atomic)
        }
    }

    // MARK: - File Path Helpers

    func p12URL(for cert: CertificateItem) -> URL {
        certsDir.appendingPathComponent(cert.p12FileName)
    }

    func provisionURL(for cert: CertificateItem) -> URL {
        certsDir.appendingPathComponent(cert.provisionFileName)
    }

    func ipaURL(for item: IPAItem) -> URL {
        (item.isSignedOutput ? signedDir : importedDir).appendingPathComponent(item.ipaFileName)
    }

    func iconImage(for item: IPAItem) -> UIImage? {
        guard let name = item.iconFileName else { return nil }
        let url = iconsDir.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    var activeCertificate: CertificateItem? {
        if let id = selectedCertId, let match = certificates.first(where: { $0.id == id }) {
            return match
        }
        return certificates.first
    }

    // MARK: - Certificates (BYOC)

    func addCertificate(
        nickname: String,
        p12SourceURL: URL,
        provisionSourceURL: URL,
        password: String
    ) throws -> CertificateItem {
        ensureDirectories()

        let p12Access = p12SourceURL.startAccessingSecurityScopedResource()
        let provAccess = provisionSourceURL.startAccessingSecurityScopedResource()
        defer {
            if p12Access { p12SourceURL.stopAccessingSecurityScopedResource() }
            if provAccess { provisionSourceURL.stopAccessingSecurityScopedResource() }
        }

        let provData = try Data(contentsOf: provisionSourceURL)
        guard let summary = ProvisionParser.parse(data: provData) else {
            throw NSError(
                domain: "SignerBox",
                code: 1001,
                userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถอ่านข้อมูลจากไฟล์ .mobileprovision ได้"]
            )
        }

        let id = UUID()
        let p12Name = "\(id.uuidString).p12"
        let provName = "\(id.uuidString).mobileprovision"

        try fm.copyItem(at: p12SourceURL, to: certsDir.appendingPathComponent(p12Name))
        try provData.write(to: certsDir.appendingPathComponent(provName), options: .atomic)
        KeychainHelper.savePassword(password, for: id)

        let item = CertificateItem(
            id: id,
            nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines),
            p12FileName: p12Name,
            provisionFileName: provName,
            provision: summary,
            addedAt: Date(),
            ocspStatus: .unknown,
            ocspMessage: nil,
            ocspCheckedAt: nil
        )

        certificates.insert(item, at: 0)
        selectedCertId = item.id
        saveDatabase()
        return item
    }

    func deleteCertificate(_ cert: CertificateItem) {
        try? fm.removeItem(at: p12URL(for: cert))
        try? fm.removeItem(at: provisionURL(for: cert))
        KeychainHelper.deletePassword(for: cert.id)
        certificates.removeAll { $0.id == cert.id }
        if selectedCertId == cert.id {
            selectedCertId = certificates.first?.id
        }
        saveDatabase()
    }

    func selectCertificate(_ cert: CertificateItem) {
        selectedCertId = cert.id
        saveDatabase()
    }

    func checkOCSP(for cert: CertificateItem) async {
        guard let idx = certificates.firstIndex(where: { $0.id == cert.id }) else { return }
        certificates[idx].ocspStatus = .checking
        certificates[idx].ocspMessage = nil

        let password = KeychainHelper.loadPassword(for: cert.id)
        let (status, _, errMsg) = await SigningService.checkCertificateOCSP(
            provisionURL: provisionURL(for: cert),
            p12URL: p12URL(for: cert),
            password: password
        )

        if let freshIdx = certificates.firstIndex(where: { $0.id == cert.id }) {
            certificates[freshIdx].ocspStatus = status
            certificates[freshIdx].ocspMessage = errMsg
            certificates[freshIdx].ocspCheckedAt = Date()
            saveDatabase()
        }
    }

    // MARK: - IPA Library

    func importIPA(from sourceURL: URL) async throws -> IPAItem {
        ensureDirectories()
        let access = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if access { sourceURL.stopAccessingSecurityScopedResource() }
        }

        let id = UUID()
        let fileName = "\(id.uuidString).ipa"
        let destURL = importedDir.appendingPathComponent(fileName)
        try fm.copyItem(at: sourceURL, to: destURL)

        do {
            let parsed = try await Task.detached(priority: .userInitiated) {
                try IPAParser.parse(ipaURL: destURL)
            }.value

            var iconFileName: String?
            if let iconData = parsed.iconPNGData {
                let iconName = "\(id.uuidString).png"
                try? iconData.write(to: iconsDir.appendingPathComponent(iconName), options: .atomic)
                iconFileName = iconName
            }

            let item = IPAItem(
                id: id,
                name: parsed.name,
                bundleId: parsed.bundleId,
                version: parsed.version,
                build: parsed.build,
                minOSVersion: parsed.minOSVersion,
                fileSize: parsed.fileSize,
                ipaFileName: fileName,
                iconFileName: iconFileName,
                importedAt: Date(),
                isSignedOutput: false,
                signedWithTeam: nil,
                provision: parsed.provision
            )

            importedIPAs.insert(item, at: 0)
            saveDatabase()
            return item
        } catch {
            try? fm.removeItem(at: destURL)
            throw error
        }
    }

    func signIPA(
        item: IPAItem,
        certificate: CertificateItem,
        options: SigningOptions,
        onStatus: @escaping @Sendable (String) -> Void
    ) async throws -> IPAItem {
        ensureDirectories()
        let id = UUID()
        let signedFileName = "\(id.uuidString).ipa"
        let outURL = signedDir.appendingPathComponent(signedFileName)
        let password = KeychainHelper.loadPassword(for: certificate.id)

        let parsed = try await SigningService.signIPA(
            sourceIPAURL: ipaURL(for: item),
            p12URL: p12URL(for: certificate),
            provisionURL: provisionURL(for: certificate),
            p12Password: password,
            certificate: certificate,
            options: options,
            outputIPAURL: outURL,
            onStatus: onStatus
        )

        var iconFileName: String?
        if let iconData = parsed.iconPNGData {
            let iconName = "\(id.uuidString).png"
            try? iconData.write(to: iconsDir.appendingPathComponent(iconName), options: .atomic)
            iconFileName = iconName
        }

        let signedItem = IPAItem(
            id: id,
            name: parsed.name,
            bundleId: parsed.bundleId,
            version: parsed.version,
            build: parsed.build,
            minOSVersion: parsed.minOSVersion,
            fileSize: parsed.fileSize,
            ipaFileName: signedFileName,
            iconFileName: iconFileName,
            importedAt: Date(),
            isSignedOutput: true,
            signedWithTeam: certificate.displayTitle,
            provision: parsed.provision ?? certificate.provision
        )

        signedIPAs.insert(signedItem, at: 0)
        saveDatabase()
        return signedItem
    }

    func deleteIPA(_ item: IPAItem) {
        try? fm.removeItem(at: ipaURL(for: item))
        if let icon = item.iconFileName {
            try? fm.removeItem(at: iconsDir.appendingPathComponent(icon))
        }
        if item.isSignedOutput {
            signedIPAs.removeAll { $0.id == item.id }
        } else {
            importedIPAs.removeAll { $0.id == item.id }
        }
        saveDatabase()
    }

    func handleIncomingFileURL(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        if ext == "ipa" {
            Task {
                do {
                    let imported = try await importIPA(from: url)
                    alertMessage = "นำเข้าไฟล์ \(imported.name) (\(imported.versionDisplay)) เรียบร้อยแล้ว"
                } catch {
                    alertMessage = "นำเข้า .ipa ไม่สำเร็จ: \(error.localizedDescription)"
                }
            }
        } else {
            alertMessage = "ได้รับไฟล์ \(url.lastPathComponent) — กรุณาไปที่แท็บ 'ใบรับรอง' แล้วกด '+' เพื่อนำเข้าคู่ไฟล์ .p12 และ .mobileprovision"
        }
    }

    func clearTemporaryFiles() {
        let tmp = fm.temporaryDirectory
        if let items = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent.hasPrefix("SignerBox-") || item.lastPathComponent.hasPrefix("ota-upload-") {
                try? fm.removeItem(at: item)
            }
        }
    }
}
