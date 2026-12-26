import SystemPackage

public extension ScanResult {
    /// The catalog and the key of an unused String Catalog key, removed by `periphery fix --kind keys`.
    var unusedLocalizedStringKey: (catalog: FilePath, key: String)? {
        guard declaration.kind == .localizedString, case .unused = annotation else { return nil }

        return (declaration.location.file.path, declaration.name)
    }

    /// The file, the modules the file is compiled into, the imported module and the 1-based line and UTF-8 column of
    /// an unused import, removed by `periphery fix --kind imports`.
    var unusedImport: (file: FilePath, fileModules: Set<String>, module: String, line: Int, column: Int)? {
        guard declaration.kind == .module, case .unused = annotation else { return nil }

        let location = declaration.location
        return (location.file.path, location.file.modules, declaration.name, location.line, location.column)
    }
}
