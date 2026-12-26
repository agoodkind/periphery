final class FixtureClass261Box<Content> {}

final class FixtureClass261Producer {}

extension FixtureClass261Box where Content == FixtureClass261Producer {
    func unusedProducerMember() {}
}

public func fixture261UnusedRetainer() {
    _ = FixtureClass261Box<Int>()
}
