import Foundation

protocol FixtureProtocol1814 {
    func produceMore()
}

struct FixtureStruct1814: FixtureProtocol1814 {
    func produceMore() {
        print(FixtureStruct1815.self)
    }
}

struct FixtureStruct1815 {}

public class FixtureClass1816 {
    public func someFunc() {
        drive(FixtureStruct1814())
    }

    private func drive(_ producer: some FixtureProtocol1814) {
        producer.produceMore()
    }
}
