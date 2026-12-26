import Configuration
@testable import TestShared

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

    func testRetainsKeysReferencedThroughGeneratedStringSymbols() {
        assertReferenced(.localizedString("generated.used"))
        assertReferenced(.localizedString("generated.count %lld"))
        assertNotReferenced(.localizedString("generated.unused"))
    }

    func testRuntimeKeyWithoutLiteralPrefix_doesNotRetainEveryKey() {
        // `runtimeString(_:)` looks up `String.LocalizationValue(key)`: the unreferenced keys stay reported.
        assertNotReferenced(.localizedString("swiftui_unused_key"))
        assertNotReferenced(.localizedString("generated.unused"))
        assertReferenced(.localizedString("generated.used"))
        assertReferenced(.localizedString("swiftui_used_key"))
    }
}
