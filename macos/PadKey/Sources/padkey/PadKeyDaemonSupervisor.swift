import Foundation

final class PadKeyDaemonSupervisor {
    private struct DaemonStatus: Decodable {
        struct Permissions: Decodable {
            let accessibilityGranted: Bool
        }

        let ok: Bool
        let permissions: Permissions
    }

    private let queue = DispatchQueue(label: "com.stellarlyyd.padkey.daemon-supervisor", qos: .utility)
    private var process: Process?

    func startIfNeeded() {
        queue.async { [weak self] in
            guard let self else { return }
            if let status = self.status(), status.ok, status.permissions.accessibilityGranted {
                return
            }
            self.stopLaunchAgent()
            self.terminateExistingDaemon()
            self.startManagedDaemon()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.process?.terminate()
            self?.process = nil
        }
    }

    private func status() -> DaemonStatus? {
        guard let url = URL(string: "http://127.0.0.1:8790/status") else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 0.8

        let semaphore = DispatchSemaphore(value: 0)
        var decoded: DaemonStatus?
        URLSession.shared.dataTask(with: request) { data, response, _ in
            defer { semaphore.signal() }
            guard
                let http = response as? HTTPURLResponse,
                (200..<300).contains(http.statusCode),
                let data
            else {
                return
            }
            decoded = try? JSONDecoder().decode(DaemonStatus.self, from: data)
        }.resume()
        _ = semaphore.wait(timeout: .now() + 1.0)
        return decoded
    }

    private func stopLaunchAgent() {
        let plist = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.stellarlyyd.padkeyd.plist")
        guard FileManager.default.fileExists(atPath: plist.path) else { return }
        _ = run("/bin/launchctl", ["bootout", "gui/\(getuid())", plist.path], timeout: 2.0)
    }

    private func terminateExistingDaemon() {
        guard let helper = daemonURL()?.path else { return }
        _ = run("/usr/bin/pkill", ["-f", helper], timeout: 1.0)
    }

    private func startManagedDaemon() {
        guard let helper = daemonURL() else { return }
        let daemon = Process()
        daemon.executableURL = helper
        daemon.environment = ProcessInfo.processInfo.environment.merging(["PADKEYD_PORT": "8790"]) { _, new in new }
        daemon.standardOutput = logHandle(named: "padkeyd.app.log") ?? FileHandle.nullDevice
        daemon.standardError = logHandle(named: "padkeyd.app.error.log") ?? FileHandle.nullDevice
        daemon.terminationHandler = { [weak self] finished in
            self?.queue.async {
                if self?.process === finished {
                    self?.process = nil
                }
            }
        }

        do {
            try daemon.run()
            process = daemon
        } catch {
            NSLog("PadKey could not start padkeyd: \(error.localizedDescription)")
        }
    }

    private func daemonURL() -> URL? {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/Resources/Tools/padkeyd")
            .standardizedFileURL
    }

    private func logHandle(named name: String) -> FileHandle? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/\(name)")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        return try? FileHandle(forWritingTo: url)
    }

    private func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return -1
        }
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
        }
        return process.terminationStatus
    }
}
