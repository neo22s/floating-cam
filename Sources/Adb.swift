// Floating Camera — MIT License. See LICENSE.

import Foundation

/// Thin wrapper around the `adb` binary. Every call blocks, so it must run off
/// the main thread.
struct Adb {
    let executable: String

    /// adb is never bundled: a GUI app has a minimal PATH, so we look in the
    /// places Homebrew and Android Studio install it.
    static func locate() -> Adb? {
        var candidates = [
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
            NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb",
            NSHomeDirectory() + "/Applications/platform-tools/adb",
        ]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for directory in path.split(separator: ":") {
                candidates.append(String(directory) + "/adb")
            }
        }
        guard let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        else { return nil }
        return Adb(executable: path)
    }

    @discardableResult
    func run(_ arguments: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    func devices() throws -> [AndroidDevice] {
        let result = try run(["devices", "-l"])
        return AndroidOutput.parseDevices(result.output)
    }

    func version() throws -> String? {
        AndroidOutput.parseVersion(try run(["version"]).output)
    }

    func shell(_ command: String, serial: String) throws -> String {
        try run(["-s", serial, "shell", command]).output
    }

    func listCameras(serial: String, jarPath: String, serverVersion: String) throws -> String {
        let remote = "/data/local/tmp/scrcpy-cameras.jar"
        _ = try run(["-s", serial, "push", jarPath, remote])
        defer { _ = try? run(["-s", serial, "shell", "rm -f \(remote)"]) }
        return try shell(
            "CLASSPATH=\(remote) app_process / com.genymobile.scrcpy.Server "
            + "\(serverVersion) list_cameras=true list_camera_sizes=true log_level=info",
            serial: serial)
    }

    /// Focal length per camera, straight from the camera service metadata. It
    /// takes about two seconds, so it runs once with the camera list.
    func focalLengths(serial: String) throws -> String {
        // Vendor-agnostic: the device section name is split on "/" (vendor_qti,
        // vendor_mediatek, …), the focal length is standard camera2 metadata, and
        // the 35 mm equivalent falls back to the sensor's physical size when the
        // manufacturer does not expose its own tag.
        let awk = #"function emit(){ if (sec!="" && f!="") { if (e=="" && pw!="" && ph!="") { d=sqrt(pw*pw+ph*ph); if (d>0) e=sprintf("%.0f", f*43.2666/d) } if (e!="") printf "cam %s focal %s eq %s\n", sec, f, e }; sec=""; f=""; e=""; pw=""; ph="" } /^== Camera HAL device/ { emit(); split($0,a,"/"); sec=a[3]; sub(/[^0-9].*/,"",sec); next } /availableFocalLengths/ { getline; if ($0 ~ /\[[0-9. ]+\]/) { gsub(/[^0-9.]/,""); f=$0 }; next } /focalLength35mm/ { getline; if ($0 ~ /\[[0-9. ]+\]/) { gsub(/[^0-9.]/,""); e=$0 }; next } /android.sensor.info.physicalSize/ { getline; if ($0 ~ /\[[0-9. ]+\]/) { gsub(/[\[\]]/,""); split($0,p," "); pw=p[1]; ph=p[2] }; next } END { emit() }"#
        return try shell("dumpsys media.camera | awk '\(awk)'", serial: serial)
    }
}
