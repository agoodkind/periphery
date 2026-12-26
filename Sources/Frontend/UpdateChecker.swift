import Configuration
import Foundation
import Logger
import Shared
import Synchronization

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

final class UpdateChecker: Sendable {
    struct Release: Sendable {
        let tag: String
        let url: URL
    }

    /// Keep the session until the process exits. Foundation on Linux can abort
    /// the process when it frees a session that has an open connection.
    /// https://github.com/swiftlang/swift-corelibs-foundation/issues/5203
    private static let urlSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 30
        return URLSession(configuration: config)
    }()

    private let logger: Logger
    private let debugLogger: ContextualLogger
    /// Only the xcode format performs the update check, because it may interfere with parsing json and csv.
    private let isEnabled: Bool
    private let latestReleaseURL: URL
    private let semaphore: DispatchSemaphore
    /// Written on the URLSession callback queue, read on the caller's thread.
    private let state = Mutex<(latestRelease: Release?, error: Error?)>((nil, nil))

    required init(logger: Logger, configuration: Configuration) {
        self.logger = logger
        debugLogger = logger.contextualized(with: "update-check")
        isEnabled = !configuration.disableUpdateCheck && configuration.outputFormat.supportsAuxiliaryOutput
        latestReleaseURL = URL(string: "https://github.com/agoodkind/periphery/releases/latest")!
        semaphore = DispatchSemaphore(value: 0)
    }

    func run() {
        guard isEnabled else { return }

        var urlRequest = URLRequest(url: latestReleaseURL)
        urlRequest.httpMethod = "HEAD"

        let task = Self.urlSession.dataTask(with: urlRequest) { [weak self] _, response, error in
            guard let self else { return }

            if let error {
                debugLogger.debug("error: \(error.localizedDescription)")
                state.withLock { $0.error = error }
                semaphore.signal()
                return
            }

            do {
                let release = try release(from: response)
                state.withLock { $0.latestRelease = release }
            } catch {
                state.withLock { $0.error = error }
                debugLogger.debug(error.localizedDescription)
            }
            semaphore.signal()
        }

        task.resume()
    }

    private func release(from response: URLResponse?) throws -> Release {
        guard let response = response as? HTTPURLResponse else {
            throw PeripheryError.updateCheckError(message: "Latest release lookup did not return an HTTP response.")
        }
        guard response.statusCode == 200 else {
            throw PeripheryError.updateCheckError(message: "Latest release lookup returned HTTP \(response.statusCode).")
        }

        let prefix = latestReleaseURL.deletingLastPathComponent().path + "/tag/"
        guard let url = response.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == latestReleaseURL.scheme, components.host == latestReleaseURL.host,
              components.port == nil, components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil,
              components.percentEncodedPath.hasPrefix(prefix)
        else {
            throw PeripheryError.updateCheckError(message: "Latest release lookup did not redirect to a fork release.")
        }

        let encodedTag = String(components.percentEncodedPath.dropFirst(prefix.count))
        guard let tag = encodedTag.removingPercentEncoding, !tag.isEmpty else {
            throw PeripheryError.updateCheckError(message: "Latest release lookup did not identify a valid release tag.")
        }

        return Release(tag: tag, url: url)
    }

    func notifyIfAvailable() {
        guard let latestRelease = state.withLock({ $0.latestRelease }) else { return }

        let latestVersion = latestRelease.tag

        debugLogger.debug("latest: \(latestVersion)")

        guard PeripheryVersion != "development" else { return }
        guard latestVersion.isVersion(greaterThan: PeripheryVersion) else { return }

        logger.info(logger.colorize("\nUpdate Available!", .boldGreen))
        let boldLatestVersion = logger.colorize(latestVersion, .bold)
        let boldLocalVersion = logger.colorize(PeripheryVersion, .bold)
        logger.info("Fork release \(boldLatestVersion) is available. The installed version is \(boldLocalVersion).")
        logger.info("Release notes: " + logger.colorize(latestRelease.url.absoluteString, .bold))
        let boldOption = logger.colorize("--disable-update-check", .bold)
        let boldScan = logger.colorize("scan", .bold)
        logger.info("To disable update checks pass the \(boldOption) option to the \(boldScan) command.")
    }

    func wait() -> Result<Release, PeripheryError> {
        let waitResult = semaphore.wait(timeout: .now() + 60)
        let (latestRelease, error) = state.withLock { ($0.latestRelease, $0.error) }

        if let error {
            return .failure(.underlyingError(error))
        }

        if waitResult == .timedOut {
            return .failure(PeripheryError.updateCheckError(message: "Timed out while checking for update."))
        }

        if let latestRelease {
            return .success(latestRelease)
        }

        return .failure(PeripheryError.updateCheckError(message: "Failed to determine latest version."))
    }
}
