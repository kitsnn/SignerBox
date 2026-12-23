import Foundation

enum OCSPStatus: String, Codable, Hashable {
    case unknown
    case checking
    case good
    case revoked

    var thaiLabel: String {
        switch self {
        case .unknown: return "ยังไม่ตรวจสอบ"
        case .checking: return "กำลังตรวจ OCSP..."
        case .good: return "ใช้งานได้ (Active)"
        case .revoked: return "ถูกเพิกถอน (Revoked)"
        }
    }
}

struct ProvisioningSummary: Codable, Hashable {
    var profileName: String
    var teamName: String
    var teamId: String
    var signingType: String
    var applicationIdentifier: String
    var allowedBundleId: String
    var expirationDate: Date?
    var provisionsAllDevices: Bool
    var deviceCount: Int

    var isExpired: Bool {
        guard let expirationDate else { return false }
        return expirationDate < Date()
    }

    var isWildcard: Bool {
        allowedBundleId.isEmpty || allowedBundleId.contains("*")
    }

    var shortTypeBadge: String {
        if provisionsAllDevices {
            return "Enterprise"
        }
        if deviceCount > 0 {
            return "\(signingType) • \(deviceCount) เครื่อง"
        }
        return signingType
    }
}

struct CertificateItem: Identifiable, Codable, Hashable {
    var id: UUID
    var nickname: String
    var p12FileName: String
    var provisionFileName: String
    var provision: ProvisioningSummary
    var addedAt: Date
    var ocspStatus: OCSPStatus
    var ocspMessage: String?
    var ocspCheckedAt: Date?

    var displayTitle: String {
        if !nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return nickname
        }
        if !provision.teamName.isEmpty {
            return provision.teamName
        }
        return provision.profileName.isEmpty ? "ใบรับรอง" : provision.profileName
    }

    func matches(bundleId: String) -> Bool {
        ProvisionParser.matches(bundleId: bundleId, allowedPattern: provision.allowedBundleId)
    }
}
