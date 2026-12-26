import Foundation

extension SourceGraph {
    public func addConditionalCompilationNames(_ names: Set<String>) {
        conditionalCompilationNames.formUnion(names)
    }

    /// Retains the declaration for a reason that only code in test files gives. Unless another reason retains it,
    /// before or after, it is not a root of the walk from the code outside test files.
    func markRetainedForTestsOnly(_ declaration: Declaration, reason: @autoclosure () -> RetentionReason) {
        if recordsExplanations {
            recordRetentionReason(reason(), for: declaration)
        }

        guard !isRetained(declaration) else {
            if retainedAsPublicOnly.remove(declaration) != nil {
                retainedForTestsOnly.insert(declaration)
            }
            return
        }

        markRetained(declaration)
        retainedForTestsOnly.insert(declaration)
    }

    public func addModulesWithIndexedConsumers(_ modules: Set<String>) {
        modulesWithIndexedConsumers.formUnion(modules)
    }

    /// Retains a public declaration of a module whose consumers are all scanned, for `retain_public`. Unless another
    /// reason retains it, before or after, it is a root of neither the walk from the code outside test files nor the
    /// walk that finds what test code uses.
    func markRetainedAsPublicOnly(_ declaration: Declaration, reason: @autoclosure () -> RetentionReason) {
        if recordsExplanations {
            recordRetentionReason(reason(), for: declaration)
        }

        guard !isRetained(declaration) else { return }

        markRetained(declaration)
        retainedAsPublicOnly.insert(declaration)
    }

    func markTestOnly(_ declaration: Declaration, entry: Declaration) {
        testOnlyEntries[declaration] = entry
        if declaration == entry {
            testOnlyDeclarations.insert(declaration)
        }
    }
}
