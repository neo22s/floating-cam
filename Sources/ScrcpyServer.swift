// Floating Camera — MIT License. See LICENSE.

import Foundation

/// Pushes `scrcpy-server` to the phone and runs it in camera mode, exposing the
/// video stream on a local TCP port through `adb forward`.
final class ScrcpyServer {
    let adb: Adb
    let serial: String
    let jarPath: String
    let version: String

    /// Called when the adb shell process exits on its own (phone unplugged,
    /// camera taken by another app, …).
    var onExit: ((Int32) -> Void)?

    private let scid: String
    private let remoteJar: String
    private var process: Process?
    private var port: Int?

    init(adb: Adb, serial: String, jarPath: String, version: String) {
        self.adb = adb
        self.serial = serial
        self.jarPath = jarPath
        self.version = version
        // scid is 31 bits, formatted in hex: it names the abstract socket as
        // scrcpy_<scid> and keeps concurrent clients from clashing.
        self.scid = String(format: "%08x", Int.random(in: 1...0x7FFF_FFFF))
        self.remoteJar = "/data/local/tmp/scrcpy-floating-\(scid).jar"
    }

    /// Bundle first, Homebrew second (development).
    static func locateJar() -> String? {
        if let url = Bundle.main.url(forResource: "scrcpy-server", withExtension: nil) {
            return url.path
        }
        let candidates = [
            "/opt/homebrew/share/scrcpy/scrcpy-server",
            "/usr/local/share/scrcpy/scrcpy-server",
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0) }
    }

    /// The server refuses to run when the version does not match exactly, so it
    /// is read from a bundled text file, from the installed `scrcpy`, or from the
    /// version the app was built against.
    static let fallbackVersion = "5.0.1"

    static func detectVersion(jarPath: String) -> String {
        if let url = Bundle.main.url(forResource: "scrcpy-server.version", withExtension: nil),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        for binary in ["/opt/homebrew/bin/scrcpy", "/usr/local/bin/scrcpy"] {
            guard FileManager.default.isExecutableFile(atPath: binary) else { continue }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: binary)
            process.arguments = ["--version"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { continue }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let text = String(decoding: data, as: UTF8.self)
            for token in text.split(whereSeparator: { $0 == " " || $0 == "\n" })
            where token.first?.isNumber == true {
                return String(token)
            }
        }
        return fallbackVersion
    }

    func start(size: AndroidSize, frameRate: Int, cameraID: Int?) throws -> Int {
        _ = try adb.run(["-s", serial, "push", jarPath, remoteJar])

        let forward = try adb.run(["-s", serial, "forward", "tcp:0", "localabstract:scrcpy_\(scid)"])
        guard let localPort = Int(forward.output.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw AndroidError.forwardFailed(forward.output)
        }
        port = localPort

        var arguments = [
            "\(version)",
            "scid=\(scid)",
            "tunnel_forward=true",
            "audio=false",
            "control=false",
            "cleanup=false",
            "video_source=camera",
            "camera_size=\(size.width)x\(size.height)",
            "camera_fps=\(frameRate)",
        ]
        if let cameraID {
            arguments.append("camera_id=\(cameraID)")
        }
        let command = "CLASSPATH=\(remoteJar) app_process / com.genymobile.scrcpy.Server "
            + arguments.joined(separator: " ")

        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: adb.executable)
        shell.arguments = ["-s", serial, "shell", command]
        let pipe = Pipe()
        shell.standardOutput = pipe
        shell.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            #if DEBUG
            FileHandle.standardError.write(data)
            #endif
        }
        shell.terminationHandler = { [weak self] finished in
            self?.onExit?(finished.terminationStatus)
        }
        try shell.run()
        process = shell
        return localPort
    }

    func stop() {
        process?.terminationHandler = nil
        process?.terminate()
        process = nil

        if let port {
            _ = try? adb.run(["-s", serial, "forward", "--remove", "tcp:\(port)"])
            self.port = nil
        }
        // Only ours: the scid is unique to this instance.
        _ = try? adb.run(["-s", serial, "shell", "pkill -f 'scid=\(scid)'"])
        _ = try? adb.run(["-s", serial, "shell", "rm -f \(remoteJar)"])
    }

    /// Removes anything a previous, crashed run may have left behind.
    static func cleanupOrphans(adb: Adb, serial: String) {
        let listing = (try? adb.shell("ls /data/local/tmp", serial: serial)) ?? ""
        for line in listing.split(separator: "\n") where line.hasPrefix("scrcpy-floating-") {
            _ = try? adb.shell("rm -f /data/local/tmp/\(line)", serial: serial)
        }
        let forwards = (try? adb.run(["forward", "--list"]).output) ?? ""
        for line in forwards.split(separator: "\n") where line.contains("localabstract:scrcpy_") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if parts.count >= 2 {
                _ = try? adb.run(["forward", "--remove", "\(parts[1])"])
            }
        }
    }
}
