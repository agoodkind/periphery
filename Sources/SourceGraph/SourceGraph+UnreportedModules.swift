import Foundation

public extension SourceGraph {
    func addUnreportedModules(_ modules: Set<String>) {
        unreportedModules.formUnion(modules)
    }

    /// Whether the file belongs to modules read only for their uses of the others.
    func isUnreported(_ file: SourceFile) -> Bool {
        !unreportedModules.isEmpty && !file.modules.isEmpty && file.modules.isSubset(of: unreportedModules)
    }
}
