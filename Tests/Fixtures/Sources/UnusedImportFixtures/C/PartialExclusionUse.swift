// Module C: Uses only a declaration of module A whose file `index_exclude` leaves out in a test

import UnusedImportFixtureA

public func makePartialExclusionWidget() -> PartialExclusionWidget {
    PartialExclusionWidget()
}
