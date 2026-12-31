// SPDX-License-Identifier: MIT

import Foundation

enum ChromeScript {
    struct Order: Codable, Equatable {
        let id: String?
        let addresses: [String]
        let active: Int
        let blank: [String]
    }

    static let read = """
        function run(argv) {
            const chrome = Application(Number(argv[0]));
            return JSON.stringify(chrome.windows().map(window => {
                const isPrivate = window.mode() !== 'normal';
                const frame = window.bounds();
                return {
                    id: JSON.stringify(window.id()), title: window.name() || '', x: frame.x, y: frame.y, width: frame.width, height: frame.height,
                    pages: isPrivate ? [] : window.tabs.url().map(address => address || ''), active: isPrivate ? 0 : window.activeTabIndex() - 1, isPrivate
                };
            }));
        }
        """

    static let open = """
        ObjC.import('Foundation');
        function run(argv) {
            const input = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
            const order = JSON.parse(ObjC.unwrap($.NSString.alloc.initWithDataEncoding(input, $.NSUTF8StringEncoding)));
            const chrome = Application(Number(argv[0]));
            let window;
            if (order.id) {
                window = chrome.windows.byId(JSON.parse(order.id));
                if (!window.tabs.url().every(address => order.blank.includes(address || ''))) return 'in use';
            } else {
                window = chrome.Window().make();
            }
            try {
                window.tabs[0].url = order.addresses[0];
                order.addresses.slice(1).forEach(address => window.tabs.push(chrome.Tab({ url: address })));
                window.activeTabIndex = order.active + 1;
            } catch (problem) { return 'partly'; }
            return 'done';
        }
        """

    static func run(_ script: String, _ pid: Int32, _ input: Data?) -> Data? {
        let process = Process()
        let (sent, received) = (Pipe(), Pipe())
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", "-e", script, String(pid)]
        process.standardInput = sent
        process.standardOutput = received
        process.standardError = FileHandle.nullDevice
        _ = fcntl(sent.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch { return nil }
        let limit = DispatchWorkItem { process.terminate() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 60, execute: limit)
        if let input { try? sent.fileHandleForWriting.write(contentsOf: input) }
        try? sent.fileHandleForWriting.close()
        let output = try? received.fileHandleForReading.readToEnd()
        process.waitUntilExit()
        limit.cancel()
        return process.terminationStatus == 0 ? output ?? Data() : nil
    }
}
