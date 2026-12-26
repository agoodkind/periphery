#if os(macOS)
    import Configuration
    @testable import ProjectDrivers
    import XCTest

    /// Pins the 3.32.0 notice that 4.0 builds each platform of an Xcode project by default.
    final class XcodeSingleBuildNoticeTest: XCTestCase {
        func testSeveralPlatformsAreAnnounced() {
            let notice = XcodeProjectDriver.singleBuildNotice(sdks: ["iphoneos", "iphonesimulator", "macosx"])

            XCTAssertEqual(notice, "periphery 4.0 will build each platform of this project (Debug) by default instead of a single build; pass '--no-every-variant' to keep the single build.")
        }

        func testSingleBuildNoticeNotPrintedWhenEveryVariantIsSetWithoutBeingGiven() {
            let configuration = Configuration()
            XCTAssertTrue(XcodeProjectDriver.announcesSingleBuild(configuration))

            configuration.everyVariant = true
            XCTAssertFalse(configuration.$everyVariant.isGiven)
            XCTAssertFalse(XcodeProjectDriver.announcesSingleBuild(configuration))

            let given = Configuration()
            given.apply(\.$everyVariant, false)
            XCTAssertFalse(XcodeProjectDriver.announcesSingleBuild(given))
        }

        func testSinglePlatformWithItsSimulatorIsNotAnnounced() {
            XCTAssertNil(XcodeProjectDriver.singleBuildNotice(sdks: ["iphoneos", "iphonesimulator"]))
        }

        func testUnknownSDKsAreNotAnnounced() {
            XCTAssertNil(XcodeProjectDriver.singleBuildNotice(sdks: ["macosx", "auto"]))
            XCTAssertNil(XcodeProjectDriver.singleBuildNotice(sdks: []))
        }
    }
#endif
