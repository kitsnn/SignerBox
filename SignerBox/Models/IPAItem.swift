import Foundation

struct IPAItem: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var bundleId: String
    var version: String
    var build: String
    var minOSVersion: String
    var fileSize: Int64
    var ipaFileName: String
    var iconFileName: String?
    var importedAt: Date
    var isSignedOutput: Bool
    var signedWithTeam: String?
    var provision: ProvisioningSummary?

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }

    var versionDisplay: String {
        if !build.isEmpty && build != version {
            return "v\(version) (\(build))"
        }
        return "v\(version)"
    }

    var bundleIdMatchesProfile: Bool {
        guard let provision else { return true }
        return ProvisionParser.matches(bundleId: bundleId, allowedPattern: provision.allowedBundleId)
    }
}
