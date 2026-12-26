@testable import App
import XCTest

final class AppTests: XCTestCase {
    func testScreens() {
        XCTAssertEqual(SnapshotOnlyView().render(), TestFixtures.expectedBadge)
        XCTAssertEqual(SharedFormatter().format(), "shared")
        Settings().usedOnlyByTests()
        AppScreen().prepareForTest()
        CrashReporter().flushOnRelease()
        XCTAssertEqual(EventsClient(endpoint: "test").endpoint, "test")
        XCTAssertEqual(PaletteSource.secondary, "secondary")
        ChainEntry().start()
        let describing: Describing = Report()
        XCTAssertEqual(describing.describeForTests(), "report")
        LegacyExporter().export()
        for pairing in PairingCatalog.all {
            XCTAssertGreaterThan(pairing.level.minimum, 0)
            XCTAssertFalse(pairing.surface.shades.isEmpty)
            XCTAssertFalse(pairing.tokens.isEmpty)
        }
    }

    func testProbe() {
        #if os(macOS)
        XCTAssertTrue(PlatformProbe.isSupported())
        #else
        XCTAssertTrue(PlatformProbe.isSupported())
        #endif
    }

    func testSharedProbe() {
        #if os(macOS)
        XCTAssertTrue(SharedProbe.isAvailable())
        DeviceGate.resetForPlatform()
        #else
        XCTAssertTrue(SharedProbe.isAvailable())
        DeviceGate.resetForPlatform()
        #endif
    }

    func testLookups() {
        XCTAssertFalse(NSLocalizedString("probe.test.key", comment: "").isEmpty)
        XCTAssertFalse(NSLocalizedString("probe.shared.key", comment: "").isEmpty)
        XCTAssertFalse(NSLocalizedString("probe.fixture.key", comment: "").isEmpty)
        XCTAssertEqual(makeFunction(name: "testKernel"), "testKernel")
        XCTAssertEqual(makeFunction(name: "sharedKernel"), "sharedKernel")
        XCTAssertEqual(loadColor(named: "ProbeTestColor"), "ProbeTestColor")
        XCTAssertEqual(loadColor(named: "ProbeSharedColor"), "ProbeSharedColor")
    }

    func testDiagnostics() {
        let metrics = LaunchMetrics(duration: 1, attempts: 2)
        print(metrics)
        XCTAssertFalse(describeStats(CacheStats(hits: 4)).isEmpty)
        print(SessionSummary(screens: 1))
    }

    func testSeeds() {
        XCTAssertEqual(DebugSeed.seedValue, "debug")
        XCTAssertEqual(SnapshotSeed.seedValue, "snapshot")
        XCTAssertEqual(SnapshotReleaseSeed.releaseValue, "snapshot")
        XCTAssertEqual(NestedSeed.nestedValue, "nested")
    }
}

private func describeStats(_ stats: CacheStats) -> String {
    "\(stats)"
}

enum TestFixtures {
    static let expectedBadge = "badge"
}

extension AppScreen {
    func prepareForTest() {}
}
