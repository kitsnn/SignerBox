import Foundation

enum ProvisionParser {
    static func parse(data: Data) -> ProvisioningSummary? {
        guard let startTag = "<?xml".data(using: .ascii),
              let endTag = "</plist>".data(using: .ascii),
              let startRange = data.range(of: startTag),
              let endRange = data.range(of: endTag, options: .backwards),
              startRange.lowerBound < endRange.upperBound else {
            return nil
        }

        let xmlData = data.subdata(in: startRange.lowerBound..<endRange.upperBound)
        guard let plistObj = try? PropertyListSerialization.propertyList(from: xmlData, options: [], format: nil),
              let dict = plistObj as? [String: Any] else {
            return nil
        }

        let profileName = (dict["Name"] as? String) ?? ""
        let teamName = (dict["TeamName"] as? String) ?? ""
        let teamIds = (dict["TeamIdentifier"] as? [String]) ?? []
        let teamId = teamIds.first ?? ""
        let expirationDate = dict["ExpirationDate"] as? Date
        let provisionsAllDevices = (dict["ProvisionsAllDevices"] as? Bool) ?? false
        let provisionedDevices = (dict["ProvisionedDevices"] as? [String]) ?? []
        let entitlements = (dict["Entitlements"] as? [String: Any]) ?? [:]
        let appIdentifier = (entitlements["application-identifier"] as? String) ?? ""
        let getTaskAllow = (entitlements["get-task-allow"] as? Bool) ?? false

        let signingType: String
        if provisionsAllDevices {
            signingType = "Enterprise"
        } else if !provisionedDevices.isEmpty {
            signingType = getTaskAllow ? "Development" : "Ad-Hoc"
        } else {
            signingType = "Distribution"
        }

        let allowedBundleId = extractAllowedBundleId(from: appIdentifier)

        return ProvisioningSummary(
            profileName: profileName,
            teamName: teamName,
            teamId: teamId,
            signingType: signingType,
            applicationIdentifier: appIdentifier,
            allowedBundleId: allowedBundleId,
            expirationDate: expirationDate,
            provisionsAllDevices: provisionsAllDevices,
            deviceCount: provisionedDevices.count
        )
    }

    static func extractAllowedBundleId(from appIdentifier: String) -> String {
        guard !appIdentifier.isEmpty else { return "*" }
        if let dotIndex = appIdentifier.firstIndex(of: ".") {
            let afterDot = appIdentifier.index(after: dotIndex)
            return String(appIdentifier[afterDot...])
        }
        return appIdentifier
    }

    static func matches(bundleId: String, allowedPattern: String) -> Bool {
        let pattern = allowedPattern.trimmingCharacters(in: .whitespacesAndNewlines)
        if pattern.isEmpty || pattern == "*" {
            return true
        }
        if pattern.hasSuffix("*") {
            let prefix = String(pattern.dropLast())
            return bundleId.hasPrefix(prefix)
        }
        return bundleId == pattern
    }
}
