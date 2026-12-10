// Floating Camera — MIT License. See LICENSE.
//
// Dev tool (F0 prototype, NOT shipped in the app).
// Proves the Android camera path end to end: adb → scrcpy-server → TCP →
// H.264 frames → AVSampleBufferDisplayLayer, with no OBS and no screen capture.
//
// Build: swiftc -O -framework AppKit -framework AVFoundation Tools/AndroidPreview.swift -o /tmp/android-preview
// Run:   /tmp/android-preview --size 1920x1080 --fps 30 --seconds 15
//
// Measure it prints: startup time to first frame, fps, layer status, CPU usage.

import AppKit
import AVFoundation
import CoreMedia
import Foundation

// MARK: - Config

struct Config {
    var size = "1920x1080"
    var fps = 30
    var seconds = 15.0
    var serial: String?
    var serverVersion = "5.0.1"
    var jar = "/opt/homebrew/share/scrcpy/scrcpy-server"
    var connectPort: Int?
}

var config = Config()
do {
    var i = 1
    let args = CommandLine.arguments
    while i < args.count {
        switch args[i] {
        case "--size": config.size = args[i + 1]; i += 2
        case "--fps": config.fps = Int(args[i + 1]) ?? 30; i += 2
        case "--seconds": config.seconds = Double(args[i + 1]) ?? 15; i += 2
        case "--serial": config.serial = args[i + 1]; i += 2
        case "--jar": config.jar = args[i + 1]; i += 2
        case "--server-version": config.serverVersion = args[i + 1]; i += 2
        case "--connect": config.connectPort = Int(args[i + 1]); i += 2
        case "--help":
            print("usage: android-preview [--size 1920x1080] [--fps 30] [--seconds 15] [--serial X]")
            exit(0)
        default: i += 1
        }
    }
}

let started = Date()

func log(_ message: String) {
    let elapsed = String(format: "%.2f", Date().timeIntervalSince(started))
    print("[\(elapsed)s] \(message)")
    fflush(stdout)
}

// MARK: - adb

struct Adb {
    let executable: String

    static func locate() -> String? {
        var candidates = [
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
            NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb",
            NSHomeDirectory() + "/Applications/platform-tools/adb",
        ]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            for dir in path.split(separator: ":") {
                candidates.append(String(dir) + "/adb")
            }
        }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func run(_ args: [String], capture: Bool = false) throws -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        let pipe = Pipe()
        if capture {
            process.standardOutput = pipe
            process.standardError = pipe
        }
        try process.run()
        var text = ""
        if capture {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            text = String(decoding: data, as: UTF8.self)
        }
        process.waitUntilExit()
        return (process.terminationStatus, text)
    }
}

func firstDevice(_ adb: Adb) -> String? {
    guard let (status, text) = try? adb.run(["devices"], capture: true), status == 0 else { return nil }
    for line in text.split(separator: "\n").dropFirst() {
        let parts = line.split(separator: "\t")
        if parts.count == 2, parts[1] == "device" {
            return String(parts[0])
        }
    }
    return nil
}

var adb: Adb?
var serial = ""

if config.connectPort == nil {
    guard let adbPath = Adb.locate() else {
        print("error: adb not found. Install: brew install --cask android-platform-tools")
        exit(1)
    }
    let tool = Adb(executable: adbPath)
    adb = tool
    log("adb: \(adbPath)")

    guard let device = config.serial ?? firstDevice(tool) else {
        print("error: no device. Enable USB debugging and accept the prompt on the phone.")
        exit(1)
    }
    serial = device
    log("device: \(device)")
}

// MARK: - Server lifecycle

let scid = String(format: "%08x", Int.random(in: 1...0x7FFF_FFFF))
let remoteJar = "/data/local/tmp/scrcpy-preview-\(scid).jar"
var server: Process?
var forwardedPort: Int?

func startServer() throws -> Int {
    guard FileManager.default.fileExists(atPath: config.jar) else {
        throw NSError(domain: "preview", code: 1,
                      userInfo: [NSLocalizedDescriptionKey: "scrcpy-server not found at \(config.jar)"])
    }
    let (pushStatus, pushOut) = try adb!.run(["-s", serial, "push", config.jar, remoteJar], capture: true)
    guard pushStatus == 0 else {
        throw NSError(domain: "preview", code: 2,
                      userInfo: [NSLocalizedDescriptionKey: "push failed: \(pushOut)"])
    }
    log("pushed server → \(remoteJar)")

    let (forwardStatus, forwardOut) = try adb!.run(
        ["-s", serial, "forward", "tcp:0", "localabstract:scrcpy_\(scid)"], capture: true)
    guard forwardStatus == 0, let port = Int(forwardOut.trimmingCharacters(in: .whitespacesAndNewlines)) else {
        throw NSError(domain: "preview", code: 3,
                      userInfo: [NSLocalizedDescriptionKey: "forward failed: \(forwardOut)"])
    }
    forwardedPort = port
    log("forward: tcp:\(port) → localabstract:scrcpy_\(scid)")

    let command = "CLASSPATH=\(remoteJar) app_process / com.genymobile.scrcpy.Server "
        + "\(config.serverVersion) scid=\(scid) tunnel_forward=true "
        + "audio=false control=false cleanup=false send_dummy_byte=false "
        + "video_source=camera camera_size=\(config.size) camera_fps=\(config.fps)"

    let process = Process()
    process.executableURL = URL(fileURLWithPath: adb!.executable)
    process.arguments = ["-s", serial, "shell", command]
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = pipe
    pipe.fileHandleForReading.readabilityHandler = { handle in
        let data = handle.availableData
        guard !data.isEmpty else { return }
        let text = String(decoding: data, as: UTF8.self)
        for line in text.split(separator: "\n") where !line.isEmpty {
            log("server: \(line)")
        }
    }
    try process.run()
    server = process
    log("server launched (\(config.serverVersion), \(config.size)@\(config.fps))")
    return port
}

func stopServer() {
    server?.terminate()
    server = nil
    if let port = forwardedPort {
        _ = try? adb!.run(["-s", serial, "forward", "--remove", "tcp:\(port)"], capture: true)
        forwardedPort = nil
    }
    // Belt and braces: kill only our server (matched by scid) and drop the jar.
    _ = try? adb!.run(["-s", serial, "shell", "pkill -f 'scid=\(scid)'"], capture: true)
    _ = try? adb!.run(["-s", serial, "shell", "rm -f \(remoteJar)"], capture: true)
}

// MARK: - H.264 parsing

let startCode = [UInt8](arrayLiteral: 0, 0, 1)

func splitNALUnits(_ bytes: [UInt8]) -> [[UInt8]] {
    var units: [[UInt8]] = []
    var index = 0
    var start: Int?
    while index + 2 < bytes.count {
        if bytes[index] == 0, bytes[index + 1] == 0, bytes[index + 2] == 1 {
            if let begin = start {
                var end = index
                while end > begin, bytes[end - 1] == 0 { end -= 1 }
                if end > begin { units.append(Array(bytes[begin..<end])) }
            }
            start = index + 3
            index += 3
        } else {
            index += 1
        }
    }
    if let begin = start, begin < bytes.count {
        var end = bytes.count
        while end > begin, bytes[end - 1] == 0 { end -= 1 }
        if end > begin { units.append(Array(bytes[begin..<end])) }
    }
    return units
}

final class H264Decoder {
    private(set) var format: CMFormatDescription?
    private var sps: [UInt8]?
    private var pps: [UInt8]?
    private(set) var width = 0
    private(set) var height = 0

    func consumeConfig(_ payload: [UInt8]) -> Bool {
        for unit in splitNALUnits(payload) {
            guard let header = unit.first else { continue }
            switch header & 0x1F {
            case 7: sps = unit
            case 8: pps = unit
            default: break
            }
        }
        guard let sps, let pps else { return format != nil }
        var description: CMFormatDescription?
        let status = sps.withUnsafeBufferPointer { spsBuffer in
            pps.withUnsafeBufferPointer { ppsBuffer in
                let pointers: [UnsafePointer<UInt8>] = [spsBuffer.baseAddress!, ppsBuffer.baseAddress!]
                let sizes: [Int] = [spsBuffer.count, ppsBuffer.count]
                return pointers.withUnsafeBufferPointer { pointerBuffer in
                    sizes.withUnsafeBufferPointer { sizeBuffer in
                        CMVideoFormatDescriptionCreateFromH264ParameterSets(
                            allocator: kCFAllocatorDefault,
                            parameterSetCount: 2,
                            parameterSetPointers: pointerBuffer.baseAddress!,
                            parameterSetSizes: sizeBuffer.baseAddress!,
                            nalUnitHeaderLength: 4,
                            formatDescriptionOut: &description)
                    }
                }
            }
        }
        guard status == noErr, let description else {
            log("format description failed (\(status))")
            return false
        }
        format = description
        let dimensions = CMVideoFormatDescriptionGetDimensions(description)
        width = Int(dimensions.width)
        height = Int(dimensions.height)
        log("format: H.264 \(width)x\(height)")
        return true
    }

    func makeSampleBuffer(_ payload: [UInt8], isKey: Bool) -> CMSampleBuffer? {
        guard let format else { return nil }
        let units = splitNALUnits(payload)
        guard !units.isEmpty else { return nil }

        // Annex-B → AVCC: 4-byte big-endian length instead of start codes.
        var avcc = [UInt8]()
        avcc.reserveCapacity(payload.count + units.count * 4)
        for unit in units {
            let count = UInt32(unit.count)
            avcc.append(UInt8((count >> 24) & 0xFF))
            avcc.append(UInt8((count >> 16) & 0xFF))
            avcc.append(UInt8((count >> 8) & 0xFF))
            avcc.append(UInt8(count & 0xFF))
            avcc.append(contentsOf: unit)
        }

        var blockBuffer: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: avcc.count,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: avcc.count,
            flags: 0,
            blockBufferOut: &blockBuffer)
        guard status == kCMBlockBufferNoErr, let blockBuffer else { return nil }

        status = avcc.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(
                with: raw.baseAddress!,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: avcc.count)
        }
        guard status == kCMBlockBufferNoErr else { return nil }

        var sampleBuffer: CMSampleBuffer?
        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: .invalid,
            decodeTimeStamp: .invalid)
        var size = avcc.count
        status = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: format,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &size,
            sampleBufferOut: &sampleBuffer)
        guard status == noErr, let sampleBuffer else { return nil }

        CMSetAttachment(sampleBuffer,
                        key: kCMSampleAttachmentKey_DisplayImmediately,
                        value: kCFBooleanTrue,
                        attachmentMode: kCMAttachmentMode_ShouldPropagate)
        if !isKey {
            CMSetAttachment(sampleBuffer,
                            key: kCMSampleAttachmentKey_NotSync,
                            value: kCFBooleanTrue,
                            attachmentMode: kCMAttachmentMode_ShouldPropagate)
        }
        return sampleBuffer
    }
}

// MARK: - UI

final class PreviewView: NSView {
    let displayLayer = AVSampleBufferDisplayLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(displayLayer)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.frame = bounds
        CATransaction.commit()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

let window = NSWindow(
    contentRect: NSRect(x: 120, y: 120, width: 960, height: 540),
    styleMask: [.titled, .closable],
    backing: .buffered,
    defer: false)
window.title = "AndroidPreview — \(config.size)@\(config.fps)"
let view = PreviewView(frame: window.contentLayoutRect)
window.contentView = view
window.makeKeyAndOrderFront(nil)
window.center()

// MARK: - Pipeline

let decoder = H264Decoder()
let layer = view.displayLayer
var frameCount = 0
var lastStats = Date()
var lastFrameCount = 0
var firstFrameAt: Date?
var running = true

func readExact(_ fd: Int32, _ count: Int) -> [UInt8]? {
    var buffer = [UInt8](repeating: 0, count: count)
    var offset = 0
    while offset < count {
        let n = buffer.withUnsafeMutableBytes { raw in
            read(fd, raw.baseAddress!.advanced(by: offset), count - offset)
        }
        if n <= 0 { return nil }
        offset += n
    }
    return buffer
}

func readUInt32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
    (UInt32(bytes[offset]) << 24) | (UInt32(bytes[offset + 1]) << 16)
        | (UInt32(bytes[offset + 2]) << 8) | UInt32(bytes[offset + 3])
}

func readUInt64(_ bytes: [UInt8], _ offset: Int) -> UInt64 {
    var value: UInt64 = 0
    for i in 0..<8 { value = (value << 8) | UInt64(bytes[offset + i]) }
    return value
}

func connect(port: Int) -> Int32? {
    let fd = socket(AF_INET, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    var address = sockaddr_in()
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = in_port_t(UInt16(port).bigEndian)
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let result = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
            connect(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    if result != 0 {
        close(fd)
        return nil
    }
    return fd
}

let port: Int
if let direct = config.connectPort {
    port = direct
    log("connecting to existing stream on port \(direct)")
} else {
    do {
        port = try startServer()
    } catch {
        print("error: \(error.localizedDescription)")
        stopServer()
        exit(1)
    }
}

DispatchQueue.global(qos: .userInitiated).async {
    // Give the server a moment to bind the abstract socket.
    Thread.sleep(forTimeInterval: 1.0)
    guard let fd = connect(port: port) else {
        log("error: cannot connect to 127.0.0.1:\(port)")
        running = false
        return
    }
    log("socket connected")

    // The first socket carries a dummy byte and a 64-byte device name before
    // the codec id. Skip whatever arrives until we see "h264".
    let h264: [UInt8] = [0x68, 0x32, 0x36, 0x34]
    var window: [UInt8] = []
    var skipped = 0
    while window.count < 200 {
        guard let byte = readExact(fd, 1) else {
            log("error: closed before the codec id")
            close(fd); running = false; return
        }
        window.append(byte[0])
        if window.count >= 4, Array(window.suffix(4)) == h264 { break }
        skipped += 1
    }
    guard window.count >= 4, Array(window.suffix(4)) == h264 else {
        log("error: never saw the h264 codec id")
        close(fd); running = false; return
    }
    if skipped > 0 {
        log("skipped \(skipped) bytes before codec id (dummy byte + device name)")
    }
    log("codec: h264")

    var packets = 0
    var configPackets = 0
    var dropped = 0

    while running {
        guard let header = readExact(fd, 12) else {
            log("socket closed by device")
            break
        }
        let flags = readUInt64(header, 0)
        let size = Int(readUInt32(header, 8))
        let isSession = (flags & 0x8000_0000_0000_0000) != 0
        if isSession {
            let width = readUInt32(header, 4)
            let height = readUInt32(header, 8)
            log("session: \(width)x\(height)")
            continue
        }
        guard var payload = readExact(fd, size) else {
            log("socket closed mid-packet")
            break
        }
        packets += 1
        let isConfig = (flags & 0x4000_0000_0000_0000) != 0
        let isKey = (flags & 0x2000_0000_0000_0000) != 0

        if isConfig {
            configPackets += 1
            _ = decoder.consumeConfig(payload)
            continue
        }
        // The payload is Annex-B; a leading 0x00 may already be consumed by the
        // start-code scanner. Keep it simple: hand the bytes as they arrive.
        if decoder.format == nil, !decoder.consumeConfig(payload) { dropped += 1; continue }
        guard let sample = decoder.makeSampleBuffer(payload, isKey: isKey) else {
            dropped += 1
            continue
        }
        if layer.status == .failed {
            log("layer failed: \(String(describing: layer.error))")
            layer.flush()
        }
        layer.enqueue(sample)
        frameCount += 1
        if firstFrameAt == nil {
            firstFrameAt = Date()
            log("first frame after \(String(format: "%.0f", Date().timeIntervalSince(started) * 1000)) ms")
        }
        payload.removeAll(keepingCapacity: true)
    }
    close(fd)
    log("stream ended (packets=\(packets) config=\(configPackets) dropped=\(dropped))")
    running = false
}

// MARK: - Stats and shutdown

let statsTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
    let now = Date()
    let elapsed = now.timeIntervalSince(lastStats)
    guard elapsed > 0 else { return }
    let frames = frameCount - lastFrameCount
    let fps = Double(frames) / elapsed
    lastStats = now
    lastFrameCount = frameCount
    let status: String
    switch layer.status {
    case .failed: status = "failed"
    case .rendering: status = "rendering"
    case .unknown: status = "unknown"
    @unknown default: status = "?"
    }
    log("fps=\(String(format: "%.1f", fps)) total=\(frameCount) layer=\(status)")
}
RunLoop.main.add(statsTimer, forMode: .common)

DispatchQueue.main.asyncAfter(deadline: .now() + config.seconds) {
    running = false
    statsTimer.invalidate()
    stopServer()
    let elapsed = Date().timeIntervalSince(started)
    log("done in \(String(format: "%.1f", elapsed)) s, \(frameCount) frames")
    let cpu = ProcessInfo.processInfo.systemUptime
    _ = cpu
    exit(0)
}

app.run()
