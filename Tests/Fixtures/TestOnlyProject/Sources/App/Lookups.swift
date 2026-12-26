import Foundation

/// Looks a shader up by name, as `MTLLibrary.makeFunction(name:)` does.
func makeFunction(name: String) -> String {
    name
}

/// Loads a color by name, as `UIColor(named:)` does.
func loadColor(named name: String) -> String {
    name
}

func loadResources() -> [String] {
    [
        NSLocalizedString("probe.app.key", comment: ""),
        NSLocalizedString("probe.shared.key", comment: ""),
        makeFunction(name: "appKernel"),
        makeFunction(name: "sharedKernel"),
        loadColor(named: "ProbeAppColor"),
        loadColor(named: "ProbeSharedColor"),
    ]
}
