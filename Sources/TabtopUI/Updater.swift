// SPDX-License-Identifier: MIT

import AppKit
import Security
import TabtopControl
import TileCore

struct Release: Decodable, Equatable {
    struct Asset: Decodable, Equatable {
        let name: String
        let address: URL
        enum CodingKeys: String, CodingKey { case name, address = "browser_download_url" }
    }
    let tag: String
    let assets: [Asset]
    let isMarkedPrerelease: Bool
    enum CodingKeys: String, CodingKey { case tag = "tag_name", assets, isMarkedPrerelease = "prerelease" }

    static let latest = URL(string: "https://api.github.com/repos/coreyhulen/tabtop/releases/latest")!
    static let recent = URL(string: "https://api.github.com/repos/coreyhulen/tabtop/releases")!
    private static let downloads = "https://github.com/coreyhulen/tabtop/releases/download/"

    var download: URL? { assets.first { $0.name == "Tabtop.zip" && $0.address.absoluteString.hasPrefix(Self.downloads) }?.address }

    static func newest(in data: Data, includingPrereleases: Bool) -> (version: ReleaseVersion, download: URL)? {
        let decoder = JSONDecoder()
        let releases = (try? decoder.decode([Release].self, from: data)) ?? (try? decoder.decode(Release.self, from: data)).map { [$0] } ?? []
        return releases.compactMap { release in
            guard let version = ReleaseVersion(release.tag), let download = release.download else { return nil }
            guard includingPrereleases || !(release.isMarkedPrerelease || version.isPrerelease) else { return nil }
            return (version, download)
        }.max { $0.version < $1.version }
    }
}

struct UpdateSource {
    let read: (URL, @escaping (Result<Data?, Error>) -> Void) -> Void
    let download: (URL, URL, @escaping (Error?) -> Void) -> Void

    static let web: UpdateSource = {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpAdditionalHeaders = ["User-Agent": "Tabtop"]
        let session = URLSession(configuration: settings)
        return UpdateSource(read: { address, done in
            session.dataTask(with: address) { data, response, error in
                let code = (response as? HTTPURLResponse)?.statusCode
                if code == 404 { return done(.success(nil)) }
                guard code == 200, let data else { return done(.failure(error ?? URLError(.badServerResponse))) }
                done(.success(data))
            }.resume()
        }, download: { address, place, done in
            session.downloadTask(with: address) { file, response, error in
                guard (response as? HTTPURLResponse)?.statusCode == 200, let file else { return done(error ?? URLError(.badServerResponse)) }
                do { try FileManager.default.moveItem(at: file, to: place) } catch { return done(error) }
                done(nil)
            }.resume()
        })
    }()
}

final class Updater {
    static let maker = "identifier \"com.coreyhulen.tabtop\" and anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] and certificate leaf[subject.OU] = \"285A9XA3DF\""
    private static let day: TimeInterval = 24 * 60 * 60

    private(set) var status = UpdateStatus.unknown { didSet { if status != oldValue { onChange() } } }
    var onChange: () -> Void = {}
    private let version: String
    private let app: URL
    private let source: UpdateSource
    private let isGenuine: (URL) -> Bool
    private let restart: (_ staged: URL) throws -> Void
    private var found: (version: ReleaseVersion, download: URL)?
    private var daily: NSBackgroundActivityScheduler?
    private var includesPrereleases = false
    private var latestCheck = 0

    init(version: String, app: URL, source: UpdateSource = .web, isGenuine: @escaping (URL) -> Bool = Updater.isSignedByMaker, restart: @escaping (_ staged: URL) throws -> Void) {
        self.version = version
        self.app = app
        self.source = source
        self.isGenuine = isGenuine
        self.restart = restart
    }

    private var isBusy: Bool {
        switch status {
        case .checking, .installing: return true
        default: return false
        }
    }

    func setIncludesPrereleases(_ value: Bool) {
        guard value != includesPrereleases else { return }
        includesPrereleases = value
        found = nil
        latestCheck += 1
        if case .installing = status { return }
        let wasChecking = status == .checking
        status = .unknown
        if wasChecking || daily != nil { try? check() }
    }

    func setAutomatic(_ value: Bool) {
        guard value != (daily != nil) else { return }
        guard value else {
            daily?.invalidate()
            daily = nil
            return
        }
        let daily = NSBackgroundActivityScheduler(identifier: "com.coreyhulen.tabtop.updates")
        daily.repeats = true
        daily.interval = Self.day
        daily.schedule { [weak self] done in
            DispatchQueue.main.async { try? self?.check() }
            done(.finished)
        }
        self.daily = daily
        try? check()
    }

    func check() throws {
        guard let current = ReleaseVersion(version) else { throw ActionError.refused("This is a development build, so there is no version to compare.") }
        guard !isBusy else { return }
        status = .checking
        latestCheck += 1
        let number = latestCheck
        source.read(includesPrereleases ? Release.recent : Release.latest) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, number == self.latestCheck else { return }
                self.finishCheck(result, current)
            }
        }
    }

    private func finishCheck(_ result: Result<Data?, Error>, _ current: ReleaseVersion) {
        found = nil
        switch result {
        case .failure: status = .failed("GitHub could not be reached. Try again later.")
        case .success(nil): status = .failed("There is no release on GitHub yet.")
        case .success(let data?):
            guard let newest = Release.newest(in: data, includingPrereleases: includesPrereleases) else {
                status = .failed("There is no Tabtop to download on GitHub.")
                return
            }
            if newest.version > current { found = newest }
            status = newest.version > current ? .available(newest.version.text) : .current
        }
    }

    func install() throws {
        guard !isBusy else { throw ActionError.refused("Tabtop is already checking for or installing an update.") }
        guard let found else { throw ActionError.refused("There is no update to install. Check for updates first.") }
        guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path), FileManager.default.isWritableFile(atPath: app.path) else {
            throw ActionError.refused("Tabtop cannot replace itself in \(app.deletingLastPathComponent().path). Move it to your Applications folder first.")
        }
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        status = .installing(found.version.text)
        let zip = folder.appendingPathComponent("Tabtop.zip")
        source.download(found.download, zip) { [weak self] error in
            DispatchQueue.global(qos: .userInitiated).async {
                let problem = error == nil ? self?.unpack(zip, in: folder, expecting: found.version) : "The update could not be downloaded. Try again later."
                DispatchQueue.main.async { self?.finishInstall(folder, problem) }
            }
        }
    }

    private func unpack(_ zip: URL, in folder: URL, expecting version: ReleaseVersion) -> String? {
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, folder.path]
        let staged = folder.appendingPathComponent("Tabtop.app")
        do { try ditto.run() } catch { return "The update could not be unpacked." }
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0, FileManager.default.fileExists(atPath: staged.path) else { return "The update could not be unpacked." }
        guard isGenuine(staged) else { return "The update is not signed by the maker of Tabtop, so it was not installed." }
        let info = NSDictionary(contentsOf: staged.appendingPathComponent("Contents/Info.plist"))
        guard (info?["CFBundleShortVersionString"] as? String).flatMap(ReleaseVersion.init) == version else { return "The update holds another version than GitHub says, so it was not installed." }
        return nil
    }

    private func finishInstall(_ folder: URL, _ problem: String?) {
        var problem = problem
        if problem == nil {
            do { try restart(folder) } catch { problem = "The update could not be started, so nothing was changed." }
        }
        guard let problem else { return }
        try? FileManager.default.removeItem(at: folder)
        status = .failed(problem)
    }

    static func isSignedByMaker(_ app: URL) -> Bool {
        var code: SecStaticCode?
        var rule: SecRequirement?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(maker as CFString, [], &rule) == errSecSuccess, let rule else { return false }
        let checks = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, checks, rule) == errSecSuccess
    }
}
