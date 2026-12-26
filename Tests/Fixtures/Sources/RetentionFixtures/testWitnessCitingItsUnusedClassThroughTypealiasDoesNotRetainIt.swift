import Foundation

protocol FixtureProtocol1810 {
    func produceMore()
}

private typealias FixtureClass1810Sequence = [FixtureClass1810]

private final class FixtureClass1810: FixtureProtocol1810 {
    func produceMore() {
        didReadNextChunk()
    }

    private func didReadNextChunk() {
        let pending: FixtureClass1810Sequence = []
        print(pending)
    }
}

public class FixtureClass1811 {
    public func someFunc() {
        let producer: FixtureProtocol1810? = nil
        producer?.produceMore()
    }
}
