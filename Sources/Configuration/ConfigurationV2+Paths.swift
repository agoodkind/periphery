import Extensions
import FilenameMatcher
import SystemPackage

extension ConfigurationV2 {
    /// The model with its relative paths and globs resolved from `directory`, the absolute directory of the file that
    /// declares them, so that a value inherited through `extends` keeps pointing where its file meant.
    ///
    /// Globs: `exclude.index`, `exclude.report`, `exclude.localized_string_catalogs`, `report.include`, `retain.files`
    /// and the `paths` of `overrides`; a glob that starts with `/` or `*` is kept, as it already matches anywhere.
    /// Paths: `project.path`, `project.package_manifest`, `project.include_local_packages`, `project.generic_config`,
    /// `project.bazel_index_store`,
    /// `build.index_store_paths`, `build.derived_data_paths`, `report.relative_to`, `report.write`, `baseline.path` and `baseline.write`.
    func resolvingRelativePaths(from directory: FilePath) -> Self {
        let glob = { (glob: String) in Self.resolve(glob: glob, from: directory) }
        let path = { (path: String) in Self.resolve(path: path, from: directory) }
        var model = self

        model.project?.path = project?.path.map(path)
        model.project?.packageManifest = project?.packageManifest.map(path)
        model.project?.includeLocalPackages = project?.includeLocalPackages?.map(path)
        model.project?.genericConfig = project?.genericConfig.map(path)
        model.project?.bazelIndexStore = project?.bazelIndexStore.map(path)
        model.build?.indexStorePaths = build?.indexStorePaths?.map(path)
        model.build?.derivedDataPaths = build?.derivedDataPaths?.map(path)
        model.exclude?.index = exclude?.index?.map(glob)
        model.exclude?.report = exclude?.report?.map { $0.resolving(with: glob) }
        model.exclude?.localizedStringCatalogs = exclude?.localizedStringCatalogs?.map(glob)
        model.retain?.files = retain?.files?.map(glob)
        model.report?.include = report?.include?.map(glob)
        model.report?.relativeTo = report?.relativeTo.map(path)
        model.report?.write = report?.write.map(path)
        model.baseline?.path = baseline?.path.map(path)
        model.baseline?.write = baseline?.write.map(path)
        model.overrides = overrides?.map { entry in
            var entry = entry
            entry.paths = entry.paths?.map(glob)
            return entry
        }

        return model
    }

    /// A relative glob made absolute from `directory`, whose own wildcard characters are escaped. Leading `..`
    /// components climb from `directory`, as they do from the current directory in the format 1.
    static func resolve(glob: String, from directory: FilePath) -> String {
        guard !glob.hasPrefix("/"), !glob.hasPrefix("*") else { return glob }

        var base = directory
        var components = glob.split(separator: "/", omittingEmptySubsequences: false)[...]

        while let first = components.first, first == ".." || first == "." {
            if first == ".." {
                base.removeLastComponent()
            }
            components = components.dropFirst()
        }

        let literalBase = FilenameMatcher.escapingGlobMetacharacters(in: base.string)
        let separator = literalBase.hasSuffix("/") ? "" : "/"
        return literalBase + separator + components.joined(separator: "/")
    }

    /// A relative path made absolute from `directory`.
    static func resolve(path: String, from directory: FilePath) -> String {
        let filePath = FilePath(path)
        guard !filePath.isAbsolute else { return path }

        return directory.pushing(filePath).lexicallyNormalized().string
    }
}

private extension ReportExclusionV2 {
    /// The entry with its glob resolved, the `:kinds` suffix of the compact form included.
    func resolving(with resolve: (String) -> String) -> Self {
        switch self {
        case let .glob(glob):
            .glob(resolve(glob))
        case let .scoped(path, kinds):
            .scoped(path: resolve(path), kinds: kinds)
        }
    }
}
