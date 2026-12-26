protocol FixtureProtocol261Marker {}
protocol FixtureProtocol261ConditionalConstraint {}

struct FixtureStruct261ConditionalElement: FixtureProtocol261ConditionalConstraint {}

struct FixtureStruct261ConditionalBox<Content> {
    let content: Content
}

extension FixtureStruct261ConditionalBox: FixtureProtocol261Marker where Content: FixtureProtocol261ConditionalConstraint {
    func unusedConditionalMember() {}
}

func fixture261ConditionalApply(_: some FixtureProtocol261Marker) {}

public func fixture261ConditionalRetainer() {
    fixture261ConditionalApply(FixtureStruct261ConditionalBox(content: FixtureStruct261ConditionalElement()))
}
