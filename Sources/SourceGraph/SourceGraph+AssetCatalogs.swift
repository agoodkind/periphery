import Foundation

/// The asset catalog facts of the graph, documented on the `SourceGraph` properties that read them.
struct AssetCatalogFacts {
    var unusedAssetCatalogSymbols: [Declaration: AssetCatalogSymbol] = [:]
    var assetCatalogNameReferences: Set<String> = []
    var assetCatalogNameReferencesInTestFiles: Set<String> = []
}

public extension SourceGraph {
    var unusedAssetCatalogSymbols: [Declaration: AssetCatalogSymbol] {
        assetCatalogFacts.unusedAssetCatalogSymbols
    }

    /// Strings that may name an asset catalog resource, from string literals, Interface Builder files and
    /// build settings. With `report_test_only`, the string literals of test files are in
    /// `assetCatalogNameReferencesInTestFiles` instead.
    var assetCatalogNameReferences: Set<String> {
        assetCatalogFacts.assetCatalogNameReferences
    }

    /// With `report_test_only`, the string literals of test files that may name an asset catalog resource.
    var assetCatalogNameReferencesInTestFiles: Set<String> {
        assetCatalogFacts.assetCatalogNameReferencesInTestFiles
    }

    internal func markUnusedAssetCatalogSymbol(_ declaration: Declaration, symbol: AssetCatalogSymbol) {
        assetCatalogFacts.unusedAssetCatalogSymbols[declaration] = symbol
    }

    func addAssetCatalogNameReferences(_ names: Set<String>) {
        assetCatalogFacts.assetCatalogNameReferences.formUnion(names)
    }

    func addAssetCatalogNameReferencesInTestFiles(_ names: Set<String>) {
        assetCatalogFacts.assetCatalogNameReferencesInTestFiles.formUnion(names)
    }
}
