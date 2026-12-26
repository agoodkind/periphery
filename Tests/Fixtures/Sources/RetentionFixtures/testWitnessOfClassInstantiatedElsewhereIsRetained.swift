import Foundation

protocol FixtureProtocol1812 {
    func produceMore()
}

private typealias FixtureClass1812Sequence = [FixtureClass1812]

private final class FixtureClass1812: FixtureProtocol1812 {
    func produceMore() {
        didReadNextChunk()
    }

    private func didReadNextChunk() {
        let pending: FixtureClass1812Sequence = []
        print(pending)
    }
}

public class FixtureClass1813 {
    public func someFunc() {
        let producer: FixtureProtocol1812 = FixtureClass1812()
        producer.produceMore()
    }
}
