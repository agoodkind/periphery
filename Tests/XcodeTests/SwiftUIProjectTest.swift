import Configuration
@testable import TestShared
#if compiler(<6.2)
    import XCTest
#endif

final class SwiftUIProjectTest: XcodeSourceGraphTestCase {
    override static func setUp() {
        super.setUp()

        let configuration = Configuration()
        configuration.schemes = ["SwiftUIProject"]
        configuration.retainRuntimeLocalizedKeys = false

        build(projectPath: SwiftUIProjectPath, configuration: configuration)
        index(configuration: configuration)
    }

    func testRetainsMainAppEntryPoint() {
        assertReferenced(.struct("SwiftUIProjectApp"))
    }

    func testDoesNotRetainPreviewProvider() {
        assertNotReferenced(.struct("PreviewOnlyView"))
        assertNotReferenced(.struct("PreviewOnlyView_PreviewProvider"))
    }

    func testRetainsPreviewOnlyCodeReferencedFromLivePreview() {
        assertReferenced(.enum("LivePreviewSampleData")) {
            self.assertReferenced(.varStatic("title"))
        }
    }

    func testRetainsTypeUsedByLocalInsideLivePreview() {
        assertReferenced(.struct("LivePreviewLocalModel")) {
            self.assertReferenced(.varInstance("title"))
        }
    }

    func testDoesNotRetainCodeReferencedOnlyFromDeadPreview() {
        assertNotReferenced(.struct("DeadPreviewedView"))
        assertNotReferenced(.enum("DeadPreviewSampleData"))
    }

    func testRetainsLibraryContentProvider() {
        assertReferenced(.struct("LibraryOnlyView"))
        assertReferenced(.struct("LibraryOnlyView_LibraryContentProvider"))
    }

    func testRetainsUIApplicationDelegateAdaptorProperty() {
        assertReferenced(.struct("SwiftUIProjectApp")) {
            self.assertReferenced(.varInstance("appDelegate"))
        }
    }

    func testRetainsUIApplicationDelegateAdaptorReferencedType() {
        assertReferenced(.class("AppDelegate"))
    }

    func testLocalizedStrings() {
        assertReferenced(.localizedString("swiftui_used_key"))
        assertReferenced(.localizedString("swiftui_text_key"))
        assertNotReferenced(.localizedString("swiftui_unused_key"))
    }

    func testRetainsKeysReferencedThroughGeneratedStringSymbols() throws {
        #if compiler(>=6.2)
            assertReferenced(.localizedString("generated.used"))
            assertReferenced(.localizedString("generated.count %lld"))
            assertNotReferenced(.localizedString("generated.unused"))
        #else
            throw XCTSkip("Generated String Catalog symbols require Xcode 26 or newer")
        #endif
    }

    func testRuntimeKeyWithoutLiteralPrefix_doesNotRetainEveryKey() {
        // `runtimeString(_:)` looks up `String.LocalizationValue(key)`: the unreferenced keys stay reported.
        assertNotReferenced(.localizedString("swiftui_unused_key"))
        assertNotReferenced(.localizedString("generated.unused"))
        #if compiler(>=6.2)
            assertReferenced(.localizedString("generated.used"))
        #endif
        assertReferenced(.localizedString("swiftui_used_key"))
    }
}
