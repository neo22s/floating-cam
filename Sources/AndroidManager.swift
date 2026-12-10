// Floating Camera — MIT License. See LICENSE.

import AppKit
import AVFoundation
import Foundation

enum AndroidError: LocalizedError {
    case noAdb
    case noDevice
    case unauthorized
    case noServer
    case forwardFailed(String)
    case connectFailed(Int)

    var errorDescription: String? {
        switch self {
        case .noAdb, .noDevice, .unauthorized, .noServer:
            return AndroidInstructions.message(for: self)
        case .forwardFailed(let output):
            return L10n.s(
                "Could not open the connection to the phone: \(output)",
                "No se pudo abrir la conexión con el teléfono: \(output)")
        case .connectFailed:
            return L10n.s(
                "The phone stopped sending video.",
                "El teléfono dejó de enviar vídeo.")
        }
    }
}

/// Owns the whole phone pipeline: adb discovery, the server on the device, the
/// H.264 stream and the layer that gets the frames.
final class AndroidManager {
    enum Status: Equatable {
        case idle
        case noAdb
        case noDevice
        case unauthorized
        case connecting
        case streaming
        case disconnected
        case failed(String)
    }

    let displayLayer = AVSampleBufferDisplayLayer()

    private(set) var devices: [AndroidDevice] = []
    private(set) var cameras: [AndroidCamera] = []
    private(set) var sizesByCamera: [Int: [AndroidSize]] = [:]
    private(set) var status: Status = .idle
    private(set) var activeSerial: String?

    /// Main thread.
    var onStatus: ((Status) -> Void)?
    var onDimensions: ((Int, Int) -> Void)?
    var onOrientation: ((Int) -> Void)?
    var onDevices: (() -> Void)?
    var onCameras: (() -> Void)?

    private let queue = DispatchQueue(label: "com.floatingcamera.android", qos: .userInitiated)
    /// The reader blocks for the whole session, so it must not share the
    /// manager's queue or stop() and the orientation poll would never run.
    private let streamQueue = DispatchQueue(label: "com.floatingcamera.android.stream")
    private var adb: Adb?
    private var server: ScrcpyServer?
    private var stream: H264Stream?
    private var orientationTimer: DispatchSourceTimer?
    private var hasEnded = false

    /// Live stream, no timestamps on the wire: the layer needs a running
    /// timebase, and every sample is stamped with the host clock on arrival.
    private var timebase: CMTimebase?

    init() {
        displayLayer.videoGravity = .resizeAspectFill
        displayLayer.backgroundColor = NSColor.black.cgColor

        var timebase: CMTimebase?
        let clock = CMClockGetHostTimeClock()
        CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault,
                                        sourceClock: clock,
                                        timebaseOut: &timebase)
        if let timebase {
            CMTimebaseSetTime(timebase, time: CMClockGetTime(clock))
            CMTimebaseSetRate(timebase, rate: 1)
            displayLayer.controlTimebase = timebase
        }
        self.timebase = timebase
    }

    // MARK: - Discovery

    func refresh() {
        queue.async { [weak self] in
            guard let self else { return }
            self.discover()
        }
    }

    private func discover() {
        guard let adb = Adb.locate() else {
            adb = nil
            publish(.noAdb)
            return
        }
        self.adb = adb

        let found = enrich((try? adb.devices()) ?? [], adb: adb)
        let ready = found.filter { $0.isReady }
        let unauthorized = found.contains { $0.isUnauthorized }

        publishDevices(found)

        guard !ready.isEmpty else {
            publish(unauthorized ? .unauthorized : .noDevice)
            return
        }

        let serial = ready[0].serial
        if cameras.isEmpty || previousSerial != serial {
            loadCameras(adb: adb, serial: serial)
            previousSerial = serial
        }
        if case .streaming = status {} else { publish(.idle) }
    }

    private var previousSerial: String?
    private var deviceNames: [String: (manufacturer: String, market: String)] = [:]

    /// `2609BPN61G` means nothing; `Xiaomi 18 Pro` does.
    private func enrich(_ devices: [AndroidDevice], adb: Adb) -> [AndroidDevice] {
        devices.map { device in
            guard device.isReady else { return device }
            var copy = device
            if let known = deviceNames[device.serial] {
                copy.manufacturer = known.manufacturer
                copy.marketName = known.market
                return copy
            }
            let output = (try? adb.shell(
                "getprop ro.product.manufacturer; getprop ro.product.marketname; getprop ro.product.model",
                serial: device.serial)) ?? ""
            let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            let manufacturer = lines.count > 0 ? lines[0] : ""
            let market = lines.count > 1 ? lines[1] : ""
            deviceNames[device.serial] = (manufacturer, market)
            copy.manufacturer = manufacturer
            copy.marketName = market
            return copy
        }
    }

    private func loadCameras(adb: Adb, serial: String) {
        guard let jar = ScrcpyServer.locateJar() else {
            publish(.failed(AndroidError.noServer.localizedDescription))
            return
        }
        let version = ScrcpyServer.detectVersion(jarPath: jar)
        guard let text = try? adb.listCameras(serial: serial, jarPath: jar, serverVersion: version) else {
            publish(.failed(L10n.s("Could not read the phone's cameras.",
                                   "No se pudieron leer las cámaras del teléfono.")))
            return
        }
        let parsedCameras = AndroidOutput.parseCameras(text)
        let parsedSizes = AndroidOutput.parseCameraSizes(text)
        let focalText = (try? adb.focalLengths(serial: serial)) ?? ""
        let focals = AndroidOutput.parseFocalLengths(focalText)
        let camerasWithFocal = parsedCameras.map { camera -> AndroidCamera in
            var copy = camera
            if let focal = focals[camera.id] {
                copy.focalMM = focal.focal
                copy.focal35mm = focal.equivalent
            }
            return copy
        }
        DispatchQueue.main.async {
            self.cameras = camerasWithFocal
            self.sizesByCamera = parsedSizes
            self.onCameras?()
        }
    }

    /// Tiers we offer for a camera, filtered by what it declares. Falls back to
    /// all four when the phone did not answer the size query.
    func availableSizes(for cameraID: Int?) -> [AndroidSize] {
        let all = [
            AndroidSize(width: 3840, height: 2160),
            AndroidSize(width: 2560, height: 1440),
            AndroidSize(width: 1920, height: 1080),
            AndroidSize(width: 1280, height: 720),
        ]
        guard let cameraID, let declared = sizesByCamera[cameraID], !declared.isEmpty else {
            return all
        }
        let filtered = all.filter { declared.contains($0) }
        return filtered.isEmpty ? all : filtered
    }

    // MARK: - Streaming

    func start(serial: String, cameraID: Int?, size: AndroidSize, frameRate: Int) {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopLocked()

            guard let adb = Adb.locate() else {
                self.publish(.noAdb)
                return
            }
            self.adb = adb
            self.activeSerial = serial
            guard let jar = ScrcpyServer.locateJar() else {
                self.publish(.failed(AndroidError.noServer.localizedDescription))
                return
            }
            self.publish(.connecting)

            ScrcpyServer.cleanupOrphans(adb: adb, serial: serial)

            let server = ScrcpyServer(
                adb: adb,
                serial: serial,
                jarPath: jar,
                version: ScrcpyServer.detectVersion(jarPath: jar))
            server.onExit = { [weak self] _ in
                self?.handleStreamEnd()
            }

            do {
                let port = try server.start(size: size, frameRate: frameRate, cameraID: cameraID)
                self.server = server
                // The device needs a moment to bind its abstract socket.
                Thread.sleep(forTimeInterval: 0.6)
                let stream = try H264Stream(port: port, queue: self.streamQueue)
                stream.onDimensions = { [weak self] width, height in
                    guard let self, width > 0, height > 0 else { return }
                    DispatchQueue.main.async {
                        self.onDimensions?(width, height)
                    }
                    self.publish(.streaming)
                }
                stream.onSample = { [weak self] sample in
                    guard let self else { return }
                    if self.displayLayer.status == .failed {
                        self.displayLayer.flush()
                    }
                    self.displayLayer.enqueue(sample)
                }
                stream.onEnd = { [weak self, weak stream] in
                    guard let self, let stream, self.stream === stream else { return }
                    self.handleStreamEnd()
                }
                self.stream = stream
                self.hasEnded = false
                stream.start()
                self.startOrientationPolling(adb: adb, serial: serial)
            } catch {
                server.stop()
                self.publish(.failed(error.localizedDescription))
            }
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopLocked()
            self?.publish(.idle)
        }
    }

    private func stopLocked() {
        stopOrientationPolling()
        // Drop the reference first: the old stream reports its end asynchronously
        // and must not be mistaken for a real disconnection.
        let current = stream
        stream = nil
        current?.stop()
        server?.stop()
        server = nil
    }

    /// scrcpy always sends a landscape stream, so how the phone is held has to
    /// be asked to the device. `dumpsys display` costs about 70 ms.
    private func startOrientationPolling(adb: Adb, serial: String) {
        stopOrientationPolling()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.5, repeating: 1.5)
        timer.setEventHandler { [weak self] in
            guard let self, self.stream != nil else { return }
            let output = (try? adb.shell("dumpsys display | grep -m1 -o 'rotation [0-9]'", serial: serial)) ?? ""
            guard let digit = output.first(where: { $0.isNumber }),
                  let rotation = Int(String(digit))
            else { return }
            DispatchQueue.main.async {
                self.onOrientation?(rotation)
            }
        }
        timer.resume()
        orientationTimer = timer
    }

    private func stopOrientationPolling() {
        orientationTimer?.cancel()
        orientationTimer = nil
    }

    private func handleStreamEnd() {
        // Both the socket and the adb shell report the end; only the first one
        // should reach the UI.
        guard !hasEnded else { return }
        hasEnded = true
        stream = nil
        server?.stop()
        server = nil
        publish(.disconnected)
        // Give the "No connection" badge a moment to be seen before retrying.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            self?.refresh()
        }
    }

    func shutdown() {
        queue.sync {
            stopLocked()
        }
    }

    // MARK: - Publishing

    private func publish(_ new: Status) {
        DispatchQueue.main.async {
            guard self.status != new else { return }
            self.status = new
            self.onStatus?(new)
        }
    }

    private func publishDevices(_ found: [AndroidDevice]) {
        DispatchQueue.main.async {
            self.devices = found
            self.onDevices?()
        }
    }
}
