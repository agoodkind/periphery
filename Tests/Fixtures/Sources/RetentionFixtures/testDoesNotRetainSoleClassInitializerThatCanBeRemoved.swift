import Foundation

public class FixtureClassSoleInitializerDefaults {
    var value = 0
    var name: String?
    lazy var count: Int = value
    static var shared: Int = 0
    var doubled: Int { value * 2 }

    init(value: Int) {
        self.value = value
    }
}

public class FixtureClassSoleConvenienceInitializerBase {
    let value: Int

    init(value: Int) {
        self.value = value
    }
}

public class FixtureClassSoleConvenienceInitializer: FixtureClassSoleConvenienceInitializerBase {
    convenience init(other: Int) {
        self.init(value: other)
    }
}
