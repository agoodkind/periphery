import SwiftUI

@available(macOS 14, *)
public enum FixtureEnum1606 {
    public static let library: ShaderLibrary = .bundle(.main)
}

@dynamicMemberLookup
public struct FixtureStruct1606 {
    public subscript(dynamicMember _: String) -> Int { 0 }
}

@available(macOS 14, *)
public final class FixtureClass1606 {
    public func makeShaders(other: FixtureStruct1606) -> [Shader] {
        let library = FixtureEnum1606.library
        _ = other.fixtureDynamicKernel
        _ = other[dynamicMember: "fixtureUsedKernel"]
        return [
            FixtureEnum1606.library.fixtureUnusedStitchable(.float(1)),
            library.fixtureUnusedVisible(.float(1)),
            shader(from: library),
            makeLibrary().fixtureSpecializedVertex(.float(1)),
            Shader(function: library[dynamicMember: "fixtureDescriptorVisible"], arguments: []),
        ]
    }

    private func shader(from library: ShaderLibrary) -> Shader {
        library.fixtureUnusedFragment(.float(1))
    }

    private func makeLibrary() -> ShaderLibrary {
        .default
    }
}
