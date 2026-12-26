public struct Formatter {
    public init() {}

    public func format(_ value: Int) -> String {
        "\(value)"
    }

    public func debugFormat(_ value: Int) -> String {
        "<\(value)>"
    }

    public func neverCalled() -> String {
        ""
    }
}

public func makeSampleValue() -> Int {
    42
}

public func neverCalledFunction() -> Int {
    0
}

public func toolHelper() -> Int {
    7
}

// periphery:ignore - exercised by the package tests
public func ignoredButTested() -> Int {
    3
}
