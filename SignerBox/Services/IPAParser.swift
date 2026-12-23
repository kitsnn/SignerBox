import Foundation
import UIKit
import ZIPFoundation

struct ParsedIPAMetadata {
    var name: String
    var bundleId: String
    var version: String
    var build: String
    var minOSVersion: String
    var fileSize: Int64
    var provision: ProvisioningSummary?
    var iconPNGData: Data?
}

enum IPAParserError: LocalizedError {
    case invalidArchive
    case missingInfoPlist
    case invalidInfoPlist

    var errorDescription: String? {
        switch self {
        case .invalidArchive:
            return "ไม่สามารถเปิดไฟล์ .ipa ได้ (ไฟล์อาจเสียหายหรือไม่ใช่ ZIP)"
        case .missingInfoPlist:
            return "ไม่พบ Payload/*.app/Info.plist ภายในไฟล์ .ipa"
        case .invalidInfoPlist:
            return "ไม่สามารถอ่านข้อมูลจาก Info.plist ได้"
        }
    }
}

enum IPAParser {
    static func parse(ipaURL: URL) throws -> ParsedIPAMetadata {
        let attrs = try FileManager.default.attributesOfItem(atPath: ipaURL.path)
        let fileSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0

        let archive: Archive
        do {
            archive = try Archive(url: ipaURL, accessMode: .read)
        } catch {
            throw IPAParserError.invalidArchive
        }

        var appPrefix: String?
        var infoEntry: Entry?
        var provisionEntry: Entry?
        var rootPNGEntries: [Entry] = []

        for entry in archive {
            let path = entry.path
            guard path.hasPrefix("Payload/") else { continue }
            let afterPayload = String(path.dropFirst("Payload/".count))
            guard let slashIdx = afterPayload.firstIndex(of: "/") else { continue }
            let appFolder = String(afterPayload[..<slashIdx])
            guard appFolder.hasSuffix(".app") else { continue }

            let candidatePrefix = "Payload/\(appFolder)/"
            if appPrefix == nil {
                appPrefix = candidatePrefix
            }
            guard candidatePrefix == appPrefix else { continue }

            let relPath = String(afterPayload[afterPayload.index(after: slashIdx)...])
            if relPath == "Info.plist" {
                infoEntry = entry
            } else if relPath == "embedded.mobileprovision" {
                provisionEntry = entry
            } else if !relPath.contains("/"), relPath.lowercased().hasSuffix(".png") {
                rootPNGEntries.append(entry)
            }
        }

        guard let infoEntry else {
            throw IPAParserError.missingInfoPlist
        }

        let infoData = try extractEntryData(entry: infoEntry, from: archive)
        guard let plistObj = try? PropertyListSerialization.propertyList(from: infoData, options: [], format: nil),
              let info = plistObj as? [String: Any],
              let bundleId = info["CFBundleIdentifier"] as? String,
              !bundleId.isEmpty else {
            throw IPAParserError.invalidInfoPlist
        }

        let fallbackName = ipaURL.deletingPathExtension().lastPathComponent
        let name = (info["CFBundleDisplayName"] as? String)
            ?? (info["CFBundleName"] as? String)
            ?? (info["CFBundleExecutable"] as? String)
            ?? fallbackName

        let version = (info["CFBundleShortVersionString"] as? String)
            ?? (info["CFBundleVersion"] as? String)
            ?? "1.0"
        let build = (info["CFBundleVersion"] as? String) ?? ""
        let minOSVersion = (info["MinimumOSVersion"] as? String) ?? ""

        var provision: ProvisioningSummary?
        if let provisionEntry, let provData = try? extractEntryData(entry: provisionEntry, from: archive) {
            provision = ProvisionParser.parse(data: provData)
        }

        let iconPrefixes = collectIconPrefixes(from: info)
        var bestIconEntry: Entry?
        var bestScore = -1
        for entry in rootPNGEntries {
            let score = scoreIconEntry(path: entry.path, prefixes: iconPrefixes)
            if score > bestScore {
                bestScore = score
                bestIconEntry = entry
            }
        }

        var iconPNGData: Data?
        if let bestIconEntry, let rawIcon = try? extractEntryData(entry: bestIconEntry, from: archive) {
            // UIImage natively decodes Apple CgBI PNGs on iOS and re-encodes standard PNG
            if let img = UIImage(data: rawIcon), let normalized = img.pngData() {
                iconPNGData = normalized
            } else {
                iconPNGData = rawIcon
            }
        }

        return ParsedIPAMetadata(
            name: name,
            bundleId: bundleId,
            version: version,
            build: build,
            minOSVersion: minOSVersion,
            fileSize: fileSize,
            provision: provision,
            iconPNGData: iconPNGData
        )
    }

    private static func extractEntryData(entry: Entry, from archive: Archive) throws -> Data {
        var data = Data()
        _ = try archive.extract(entry) { chunk in
            data.append(chunk)
        }
        return data
    }

    private static func collectIconPrefixes(from info: [String: Any]) -> [String] {
        var result: [String] = []
        func add(_ val: Any?) {
            if let str = val as? String, !str.isEmpty {
                result.append(str)
            } else if let arr = val as? [String] {
                result.append(contentsOf: arr.filter { !$0.isEmpty })
            }
        }

        if let icons = info["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any] {
            add(primary["CFBundleIconFiles"])
            add(primary["CFBundleIconName"])
        }
        if let ipadIcons = info["CFBundleIcons~ipad"] as? [String: Any],
           let primary = ipadIcons["CFBundlePrimaryIcon"] as? [String: Any] {
            add(primary["CFBundleIconFiles"])
            add(primary["CFBundleIconName"])
        }
        add(info["CFBundleIconFiles"])
        add(info["CFBundleIconFile"])
        return Array(Set(result))
    }

    private static func scoreIconEntry(path: String, prefixes: [String]) -> Int {
        let base = URL(fileURLWithPath: path).lastPathComponent.lowercased()
        guard base.hasSuffix(".png") else { return -1 }

        var score = 0
        var matched = false
        for prefix in prefixes {
            let clean = prefix.replacingOccurrences(of: ".png", with: "", options: .caseInsensitive).lowercased()
            if !clean.isEmpty, base == "\(clean).png" || base.hasPrefix(clean) {
                matched = true
                score += 100
                break
            }
        }
        if !matched {
            if base.contains("appicon") || base.hasPrefix("icon") {
                score += 40
            } else {
                return -1
            }
        }

        if base.contains("@3x") { score += 35 }
        else if base.contains("@2x") { score += 25 }
        if base.contains("60x60") || base.contains("76x76") || base.contains("180") || base.contains("120") {
            score += 20
        }
        if base.contains("~ipad") { score -= 3 }
        return score
    }
}
