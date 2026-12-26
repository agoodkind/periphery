@testable import TestShared
import XCTest

extension RetentionTest {
    func testWitnessCitingItsUnusedClassThroughTypealiasDoesNotRetainIt() {
        analyze(retainPublic: true) {
            assertReferenced(.protocol("FixtureProtocol1810")) {
                self.assertReferenced(.functionMethodInstance("produceMore()"))
            }
            assertNotReferenced(.class("FixtureClass1810"))
            assertNotReferenced(.typealias("FixtureClass1810Sequence"))
        }
    }

    func testWitnessOfClassInstantiatedElsewhereIsRetained() {
        analyze(retainPublic: true) {
            assertReferenced(.class("FixtureClass1812")) {
                self.assertReferenced(.functionMethodInstance("produceMore()"))
                self.assertReferenced(.functionMethodInstance("didReadNextChunk()"))
            }
            assertReferenced(.typealias("FixtureClass1812Sequence"))
        }
    }

    func testWitnessOfTypeUsedOnlyGenericallyIsRetained() {
        analyze(retainPublic: true) {
            assertReferenced(.struct("FixtureStruct1814")) {
                self.assertReferenced(.functionMethodInstance("produceMore()"))
            }
            assertReferenced(.struct("FixtureStruct1815"))
        }
    }
}
