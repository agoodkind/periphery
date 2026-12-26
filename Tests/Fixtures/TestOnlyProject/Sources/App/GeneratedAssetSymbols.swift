import AssetSupport
import Foundation

private let resourceBundle = Foundation.Bundle.main

extension ColorResource {
    static let probeApp = ColorResource(name: "ProbeAppColor", bundle: resourceBundle)
    static let probeShared = ColorResource(name: "ProbeSharedColor", bundle: resourceBundle)
    static let probeTest = ColorResource(name: "ProbeTestColor", bundle: resourceBundle)
}
