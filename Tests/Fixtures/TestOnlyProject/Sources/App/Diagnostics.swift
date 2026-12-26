/// Built by the app, printed by tests only.
struct LaunchMetrics {
    let duration: Int
    let attempts: Int
}

/// Built by the app, interpolated by a test helper only, through its parameter.
struct CacheStats {
    let hits: Int
}

/// Built and printed by the app, printed by tests too.
struct SessionSummary {
    let screens: Int
}

func collectDiagnostics() -> (LaunchMetrics, CacheStats) {
    let summary = SessionSummary(screens: 3)
    print(summary)
    return (LaunchMetrics(duration: 1, attempts: 2), CacheStats(hits: 4))
}
