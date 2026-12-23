import Foundation

struct SigningOptions: Equatable {
    var customName: String = ""
    var customBundleId: String = ""
    var customVersion: String = ""
    var autoMatchProfileBundleId: Bool = true
    var adhoc: Bool = false
    var removeProvision: Bool = false
}
