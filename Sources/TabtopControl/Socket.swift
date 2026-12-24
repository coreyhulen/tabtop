// SPDX-License-Identifier: MIT

import Darwin
import Foundation

public enum ControlSocket {
    public static let longestRequest = 1 << 20

    public static func url(in folder: URL) -> URL { folder.appendingPathComponent("control.sock") }

    static func withAddress<Result>(_ url: URL, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Result) throws -> Result {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(url.path.utf8CString)
        guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw ControlError.failed("The path of Tabtop's socket is too long: \(url.path)") }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.map { UInt8(bitPattern: $0) }) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    static func make() throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw ControlError.failed("Could not make a socket: \(reason())") }
        prepare(descriptor)
        return descriptor
    }

    static func prepare(_ descriptor: Int32) {
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
    }

    static func setTimeout(_ descriptor: Int32, reading: TimeInterval?, writing: TimeInterval) {
        func set(_ option: Int32, _ seconds: TimeInterval) {
            var time = timeval(tv_sec: Int(seconds), tv_usec: Int32((seconds - seconds.rounded(.down)) * 1_000_000))
            setsockopt(descriptor, SOL_SOCKET, option, &time, socklen_t(MemoryLayout<timeval>.size))
        }
        set(SO_RCVTIMEO, reading ?? 0)
        set(SO_SNDTIMEO, writing)
    }

    static func peer(_ descriptor: Int32) -> uid_t? {
        var user = uid_t()
        var group = gid_t()
        return getpeereid(descriptor, &user, &group) == 0 ? user : nil
    }

    static func connect(to url: URL) throws -> Int32? {
        let descriptor = try make()
        let status = try withAddress(url) { Darwin.connect(descriptor, $0, $1) }
        if status == 0 { return descriptor }
        let problem = errno
        close(descriptor)
        if [ENOENT, ECONNREFUSED, ENOTSOCK].contains(problem) { return nil }
        throw ControlError.failed("Could not reach Tabtop: \(String(cString: strerror(problem)))")
    }

    static func write(_ data: Data, to descriptor: Int32) -> Bool {
        data.withUnsafeBytes { bytes in
            var sent = 0
            while sent < bytes.count {
                let count = Darwin.write(descriptor, bytes.baseAddress! + sent, bytes.count - sent)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { return false }
                sent += count
            }
            return true
        }
    }

    enum Line { case line(Data), tooLong, ended }

    static func readLine(_ descriptor: Int32, _ rest: inout Data, limit: Int, until deadline: Date = .distantFuture) -> Line {
        var searched = 0
        while true {
            if let end = rest[(rest.startIndex + searched)...].firstIndex(of: 10) {
                let line = Data(rest[..<end])
                rest = Data(rest[(end + 1)...])
                return .line(line)
            }
            searched = rest.count
            guard rest.count <= limit else { return .tooLong }
            guard Date() < deadline else { return .ended }
            var chunk = [UInt8](repeating: 0, count: 65536)
            let count = read(descriptor, &chunk, chunk.count)
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { return .ended }
            rest.append(contentsOf: chunk[..<count])
        }
    }

    static func reason() -> String { String(cString: strerror(errno)) }
}

public final class ControlServer {
    private let url: URL
    private let allowed: uid_t
    private let respond: (Request) -> Response
    private let begin: (_ isFirst: Bool) -> Data
    private let workers = DispatchQueue(label: "tabtop.control", qos: .userInitiated, attributes: .concurrent)
    private let writer = DispatchQueue(label: "tabtop.control.watch")
    private let lock = NSLock()
    private var listener: Int32 = -1
    private var source: DispatchSourceRead?
    private var open = 0
    private var watchers: [Watcher] = []
    private var identity: (device: dev_t, file: ino_t)?

    private final class Watcher {
        let descriptor: Int32
        let source: DispatchSourceRead
        var isClosed = false

        init(_ descriptor: Int32, queue: DispatchQueue) {
            self.descriptor = descriptor
            source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
            source.setCancelHandler {
                self.isClosed = true
                close(descriptor)
            }
        }

        var hasLeft: Bool {
            var byte: UInt8 = 0
            let count = recv(descriptor, &byte, 1, MSG_DONTWAIT)
            return count == 0 || count < 0 && errno != EAGAIN && errno != EINTR
        }
    }

    static let mostConnections = 32
    static let patience: TimeInterval = 10

    public init(folder: URL, allowed: uid_t = getuid(), begin: @escaping (_ isFirst: Bool) -> Data = { _ in Data() }, respond: @escaping (Request) -> Response) {
        url = ControlSocket.url(in: folder)
        self.allowed = allowed
        self.begin = begin
        self.respond = respond
    }

    deinit { stop() }

    public var isWatched: Bool { lock.withLock { !watchers.isEmpty } }

    public func start() throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard chmod(folder.path, 0o700) == 0 else { throw ControlError.failed("Could not make Tabtop's folder private: \(ControlSocket.reason())") }
        try removeStaleSocket()
        let descriptor = try ControlSocket.make()
        guard try ControlSocket.withAddress(url, { bind(descriptor, $0, $1) }) == 0, chmod(url.path, 0o600) == 0, listen(descriptor, 16) == 0 else {
            let reason = ControlSocket.reason()
            close(descriptor)
            throw ControlError.failed("Could not open Tabtop's socket: \(reason)")
        }
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
        listener = descriptor
        identity = Self.identity(of: url)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: workers)
        source.setEventHandler { [weak self] in self?.accept(from: descriptor) }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    public func stop() {
        guard listener >= 0 else { return }
        listener = -1
        source?.cancel()
        source = nil
        if let identity, let now = Self.identity(of: url), now == identity { unlink(url.path) }
        let left = lock.withLock { () -> [Watcher] in
            defer { watchers = [] }
            return watchers
        }
        left.forEach { $0.source.cancel() }
    }

    private static func identity(of url: URL) -> (dev_t, ino_t)? {
        var info = stat()
        return lstat(url.path, &info) == 0 ? (info.st_dev, info.st_ino) : nil
    }

    private func removeStaleSocket() throws {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return }
        guard info.st_mode & S_IFMT == S_IFSOCK, info.st_uid == getuid() else { throw ControlError.failed("Something else is at \(url.path), so it was left alone.") }
        if let other = try ControlSocket.connect(to: url) {
            close(other)
            throw ControlError.failed("Another Tabtop already answers commands.")
        }
        unlink(url.path)
    }

    private func accept(from listener: Int32) {
        while true {
            let descriptor = Darwin.accept(listener, nil, nil)
            guard descriptor >= 0 else { return }
            ControlSocket.prepare(descriptor)
            _ = fcntl(descriptor, F_SETFL, 0)
            guard ControlSocket.peer(descriptor) == allowed, lock.withLock({ open + watchers.count < Self.mostConnections }) else {
                close(descriptor)
                continue
            }
            lock.withLock { open += 1 }
            workers.async { [weak self] in
                self?.serve(descriptor)
                self?.lock.withLock { self?.open -= 1 }
            }
        }
    }

    private func serve(_ descriptor: Int32) {
        ControlSocket.setTimeout(descriptor, reading: 2, writing: 2)
        var rest = Data()
        func finish(_ response: Response) {
            if var data = try? JSONEncoder().encode(response) {
                data.append(10)
                _ = ControlSocket.write(data, to: descriptor)
            }
            close(descriptor)
        }
        switch ControlSocket.readLine(descriptor, &rest, limit: ControlSocket.longestRequest, until: Date() + Self.patience) {
        case .ended: close(descriptor)
        case .tooLong: finish(.failure(.usage("The request is larger than 1 MB.")))
        case .line(let line):
            guard let request = try? JSONDecoder().decode(Request.self, from: line) else { return finish(.failure(.usage("The request is not valid."))) }
            if request.isWatch, request.version == Request.currentVersion { return watch(descriptor) }
            finish(DispatchQueue.main.sync { [weak self] in
                guard let self, self.listener >= 0 else { return .failure(.notRunning("Tabtop is quitting.")) }
                return self.respond(request)
            })
        }
    }

    private func watch(_ descriptor: Int32) {
        let watcher = Watcher(descriptor, queue: writer)
        watcher.source.setEventHandler { [weak self, weak watcher] in
            if let watcher, watcher.hasLeft { self?.drop(watcher) }
        }
        DispatchQueue.main.async { [weak self] in
            defer { watcher.source.resume() }
            guard let self, self.listener >= 0 else { return watcher.source.cancel() }
            let first = self.begin(!self.isWatched)
            self.lock.withLock { self.watchers.append(watcher) }
            self.send(first, to: [watcher])
        }
    }

    private func drop(_ watcher: Watcher) {
        lock.withLock { watchers.removeAll { $0 === watcher } }
        watcher.source.cancel()
    }

    public func publish(_ line: Data) { send(line, to: lock.withLock { watchers }) }

    private func send(_ line: Data, to watchers: [Watcher]) {
        writer.async { [weak self] in
            for watcher in watchers where !watcher.isClosed && !ControlSocket.write(line, to: watcher.descriptor) { self?.drop(watcher) }
        }
    }
}

public enum ControlClient {
    private static func connect(_ folder: URL) throws -> Int32 {
        guard let descriptor = try ControlSocket.connect(to: ControlSocket.url(in: folder)) else { throw ControlError.notRunning("Tabtop is not running.") }
        guard ControlSocket.peer(descriptor) == getuid() else {
            close(descriptor)
            throw ControlError.failed("Another user is answering at Tabtop's socket, so nothing was sent.")
        }
        return descriptor
    }

    private static func send(_ request: Request, to descriptor: Int32) throws {
        var data = try JSONEncoder().encode(request)
        guard data.count <= ControlSocket.longestRequest else { throw ControlError.usage("That is larger than 1 MB.") }
        data.append(10)
        _ = ControlSocket.write(data, to: descriptor)
    }

    public static func ask(_ request: Request, folder: URL, patience: TimeInterval = 15) throws -> Response {
        let descriptor = try connect(folder)
        defer { close(descriptor) }
        ControlSocket.setTimeout(descriptor, reading: patience, writing: patience)
        try send(request, to: descriptor)
        var rest = Data()
        guard case .line(let line) = ControlSocket.readLine(descriptor, &rest, limit: 64 << 20), let response = try? JSONDecoder().decode(Response.self, from: line) else {
            throw ControlError.failed("Tabtop did not answer. It may have quit.")
        }
        return response
    }

    public static func watch(_ request: Request, folder: URL, _ body: (Data) -> Bool) throws {
        let descriptor = try connect(folder)
        defer { close(descriptor) }
        ControlSocket.setTimeout(descriptor, reading: nil, writing: 5)
        try send(request, to: descriptor)
        var rest = Data()
        while case .line(let line) = ControlSocket.readLine(descriptor, &rest, limit: 64 << 20) {
            if !body(line) { return }
        }
        throw ControlError.notRunning("Tabtop quit.")
    }
}
