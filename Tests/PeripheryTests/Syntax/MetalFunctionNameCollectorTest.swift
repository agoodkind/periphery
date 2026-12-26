import SourceGraph
import SwiftParser
import SwiftSyntax
@testable import SyntaxAnalysis
import SystemPackage
import XCTest

final class MetalFunctionNameCollectorTest: XCTestCase {
    private func runtimeLibraryCalls(_ source: String) -> [String] {
        let syntax = Parser.parse(source: source)
        let file = SourceFile(path: FilePath("/fixture.swift"), modules: ["Fixture"])
        let converter = SourceLocationConverter(fileName: "/fixture.swift", tree: syntax)
        return MetalFunctionNameCollector
            .collect(from: syntax, file: file, locationConverter: converter)
            .runtimeLibrarySites
            .map(\.call)
    }

    private func candidates(_ source: String) -> [MetalFunctionNameCollector.Candidate] {
        let syntax = Parser.parse(source: source)
        let file = SourceFile(path: FilePath("/fixture.swift"), modules: ["Fixture"])
        let converter = SourceLocationConverter(fileName: "/fixture.swift", tree: syntax)
        return MetalFunctionNameCollector
            .collect(from: syntax, file: file, locationConverter: converter)
            .candidates
    }

    /// The names the syntax alone recognizes.
    private func names(_ source: String) -> [String?] {
        candidates(source).filter { $0.propertyLocation == nil }.map(\.reference.name)
    }

    /// The names that need the index store to confirm them, with the position it must confirm.
    private func lookups(_ source: String) -> [String] {
        candidates(source).compactMap { candidate in
            candidate.propertyLocation.map { "\(candidate.reference.name ?? "nil")@\($0.line):\($0.column)" }
        }
    }

    func testRecognizesTheShaderLibraryLookups() {
        let source = """
        func f(name: String) {
            _ = ShaderLibrary.ripple
            _ = ShaderLibrary.default.wave(.float(1))
            _ = ShaderLibrary.bundle(.module).glow
            _ = ShaderLibrary(url: url).pixel
            _ = ShaderLibrary.default[dynamicMember: "shine"]
            _ = ShaderLibrary.bundle(.module)[dynamicMember: name]
            _ = ShaderFunction(library: .default, name: "blur")
            _ = OtherLibrary.default.notAShader
        }
        """

        XCTAssertEqual(names(source), ["ripple", "wave", "glow", "pixel", "shine", nil, "blur"])
    }

    func testProposesTheLookupsOnOtherExpressionsForConfirmation() {
        let source = """
        func f(library: ShaderLibrary, name: String) {
            _ = library.wave
            _ = Holder.library.glow(.float(1))
            _ = makeLibrary().pixel
            _ = library[dynamicMember: "shine"]
            _ = library[dynamicMember: name]
            _ = ShaderLibrary.default.ripple
            _ = library.wave(_:)
            _ = values[0]
            descriptor.name = "kernel"
            descriptor.label = name
        }
        """

        XCTAssertEqual(names(source), ["ripple"])
        XCTAssertEqual(lookups(source), [
            "wave@2:17", "glow@3:24", "library@3:16", "pixel@4:23", "shine@5:16", "nil@6:16", "kernel@10:16",
        ])
    }

    func testRecognizesTheCallsThatCreateALibraryAtRunTime() {
        let source = """
        func f(device: MTLDevice, url: URL, data: DispatchData, descriptor: MTLStitchedLibraryDescriptor) throws {
            _ = try device.makeLibrary(source: "", options: nil)
            _ = try device.makeLibrary(source: "")
            _ = try device.makeLibrary(URL: url)
            _ = try device.makeLibrary(filepath: "a.metallib")
            _ = try device.makeLibrary(data: data)
            _ = try device.makeLibrary(stitchedDescriptor: descriptor)
            _ = try device.makeBinaryArchive(descriptor: MTLBinaryArchiveDescriptor())
        }
        """

        XCTAssertEqual(runtimeLibraryCalls(source), [
            "makeLibrary(source:)", "makeLibrary(source:)", "makeLibrary(URL:)", "makeLibrary(filepath:)",
            "makeLibrary(data:)", "makeLibrary(stitchedDescriptor:)", "makeBinaryArchive",
        ])
    }

    func testRecognizesABinaryArchiveType() {
        XCTAssertEqual(runtimeLibraryCalls("var archive: MTLBinaryArchive?"), ["MTLBinaryArchive"])
    }

    func testIgnoresTheDefaultLibrary() {
        let source = """
        func f(device: MTLDevice) throws {
            _ = device.makeDefaultLibrary()
            _ = try device.makeDefaultLibrary(bundle: .main)
            _ = device.makeLibrary()
            _ = try device.makeLibrary(bundle: .main)
        }
        """

        XCTAssertEqual(runtimeLibraryCalls(source), [])
    }
}
