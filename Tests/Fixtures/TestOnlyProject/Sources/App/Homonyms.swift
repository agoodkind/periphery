enum DebugSeed {
    static let seedValue = "debug"
}

/// Used by the app, but only tests read `seedValue`, named like the member the app reads in the compiled clause.
enum SnapshotSeed {
    static let label = "label"
    static let seedValue = "snapshot"
}

enum ReleaseSeed {
    static let releaseValue = "release"
}

/// Used by the app, but only tests read `releaseValue`, named like the member the app reads in the uncompiled clause.
enum SnapshotReleaseSeed {
    static let label = "label"
    static let releaseValue = "snapshot"
}

/// Used by tests, and by the app only in an uncompiled block nested in a compiled clause.
enum NestedSeed {
    static let nestedValue = "nested"
}

func launchSeed() -> String {
    print(SnapshotSeed.label, SnapshotReleaseSeed.label)
    #if DEBUG
    #if !DEBUG
    print(NestedSeed.nestedValue)
    #endif
    return "é" + DebugSeed.seedValue
    #else
    return ReleaseSeed.releaseValue
    #endif
}
