import ArgumentParser
import Foundation
import Shared

struct ClearCacheCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "clear-cache",
        abstract: "Clear periphery' build cache"
    )

    func run() throws {
        try CacheManager.clearIncludingLegacy()
    }
}
