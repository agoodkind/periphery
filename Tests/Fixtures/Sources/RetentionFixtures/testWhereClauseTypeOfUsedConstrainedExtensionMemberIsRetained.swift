protocol FixtureProtocol261Constraint {}

struct FixtureStruct261Element: FixtureProtocol261Constraint {}

struct FixtureStruct261Wrapper<Content> {
    let content: Content
}

extension FixtureStruct261Wrapper where Content: FixtureProtocol261Constraint {
    func usedConstrainedMember() {}
}

public func fixture261UsedRetainer() {
    FixtureStruct261Wrapper(content: FixtureStruct261Element()).usedConstrainedMember()
}
