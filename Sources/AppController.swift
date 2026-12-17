// Floating Camera — MIT License. See LICENSE.

import AppKit
import AVFoundation

final class AppController {
    private(set) var settings: AppSettings
    private(set) var cameras: [CameraDeviceInfo] = []
    private(set) var isOverlayVisible = false

    private let store = SettingsStore()
    private let camera = CameraManager()
    private let android = AndroidManager()
    private var androidRetry: DispatchWorkItem?
    private var hasAndroidStreamed = false
    private var androidFacing = "back"
    private var androidRotation = 0
    /// The source's own aspect, before any rotation is applied.
    private var naturalAspect = CGSize(width: 16, height: 9)
    private lazy var menu = MenuController(app: self)
    private lazy var updater = Updater()
    private let aboutWindow = AboutWindowController()
    private var overlay: OverlayWindowController?
    private var cursorHighlight: CursorHighlightController?
    private var keysOverlay: KeysOverlayController?
    private var hotKey: GlobalHotKey?
    private var screenObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?
    private var saveWorkItem: DispatchWorkItem?

    private(set) var isFullScreen = false
    private var frameBeforeFullScreen: NSRect?
    private var fullScreenHotKey: GlobalHotKey?
    private var cameraAspect = CGSize(width: 16, height: 9)
    private var wantsOverlayVisible = true
    private var isStartingCamera = false
    private var isSwitchingCamera = false

    var activeCameraID: String? { camera.activeDeviceID }
    var supportedResolutions: Set<CameraResolution> { camera.supportedResolutions }

    init() {
        settings = store.load()
        L10n.language = settings.language

        camera.onDevicesChanged = { [weak self] devices in
            self?.handleDevices(devices)
        }

        android.onStatus = { [weak self] status in
            self?.handleAndroidStatus(status)
        }
        android.onDimensions = { [weak self] width, height in
            self?.handleAndroidDimensions(width: width, height: height)
        }
        android.onOrientation = { [weak self] rotation in
            self?.handleAndroidOrientation(rotation)
        }
        android.onDevices = { [weak self] in
            guard let self else { return }
            self.menu.refresh()
            self.maybeStartAndroid()
        }
        android.onCameras = { [weak self] in
            self?.menu.refresh()
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleScreenChange()
        }
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshAccessibilityState()
        }
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
        saveWorkItem?.cancel()
    }

    func start() {
        menu.present()
        hotKey = GlobalHotKey { [weak self] in
            self?.toggleOverlay()
        }
        hotKey?.register()
        fullScreenHotKey = GlobalHotKey(keyCode: 3 /* F */, id: 2) { [weak self] in
            self?.toggleFullScreen()
        }
        fullScreenHotKey?.register()
        cursorHighlight = CursorHighlightController(settings: settings)
        keysOverlay = KeysOverlayController(settings: settings)
        keysOverlay?.screenProvider = { [weak self] in self?.overlay?.screen }
        applyScreenOverlays()
        if settings.keysOverlayEnabled, !KeysOverlayController.isAccessibilityTrusted {
            KeysOverlayController.requestAccessibility()
        }
        showOverlay()
        camera.refreshDevices()
        android.refresh()

        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            self?.updater.checkIfDue()
        }

    }

    /// Keeps the Mac camera list available even while the phone is the source.
    func refreshCameraList() {
        camera.refreshDevices()
    }

    func checkForUpdates() {
        updater.checkNow()
    }

    func showAbout() {
        aboutWindow.show()
    }

    func refreshAccessibilityState() {
        keysOverlay?.refreshAccessibilityState()
    }

    func openAccessibilitySettings() {
        NSApp.activate(ignoringOtherApps: true)
        KeysOverlayController.requestAccessibility()
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    func setLanguage(_ language: AppLanguage) {
        guard settings.language != language else { return }
        settings.language = language
        L10n.language = language
        saveSoon()
        menu.updateStatusIcon()
    }

    func shutdown() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
            self.activeObserver = nil
        }
        saveNow()
        camera.shutdown()
        androidRetry?.cancel()
        android.shutdown()
        hotKey?.unregister()
        hotKey = nil
        fullScreenHotKey?.unregister()
        fullScreenHotKey = nil
        cursorHighlight?.stop()
        keysOverlay?.stop()
        aboutWindow.close()
    }

    func toggleOverlay() {
        isOverlayVisible ? hideOverlay() : showOverlay()
    }

    func showOverlay() {
        wantsOverlayVisible = true
        if let overlay {
            overlay.show()
            setOverlayVisible(true)
        }
        ensureSourceRunning()
    }

    func hideOverlay() {
        if isFullScreen { exitFullScreen() }
        wantsOverlayVisible = false
        overlay?.hide()
        setOverlayVisible(false)
        camera.stop()
        android.stop()
    }

    func setShape(_ shape: OverlayShape) {
        guard settings.shape != shape else { return }
        settings.shape = shape
        saveSoon()
        updateGeometry(keepCenter: true)
        applyOverlaySettings()
    }

    func setCustomSize(_ width: Double) {
        settings.customWidth = min(max(width, 160), 800)
        saveSoon()
        updateGeometry(keepCenter: true)
        applyOverlaySettings()
    }

    func setCornerRadius(_ radius: Double) {
        settings.cornerRadius = min(max(radius, 0), 100)
        saveSoon()
        applyOverlaySettings()
    }

    func setBorderWidth(_ width: BorderWidth) {
        guard settings.borderWidth != width else { return }
        settings.borderWidth = width
        saveSoon()
        applyOverlaySettings()
    }

    func setBorderColor(_ color: BorderColor) {
        guard settings.borderColor != color else { return }
        settings.borderColor = color
        saveSoon()
        applyOverlaySettings()
    }

    func setOpacity(_ opacity: Double) {
        settings.opacity = min(max(opacity, 0.1), 1)
        saveSoon()
        applyOverlaySettings()
    }

    func setZoom(_ zoom: Double) {
        settings.zoom = min(max(zoom, 1), 3)
        saveSoon()
        applyOverlaySettings()
    }

    // MARK: - Screen overlays (cursor highlight and keys)

    func toggleCursorHighlight() {
        setCursorHighlightEnabled(!settings.cursorHighlightEnabled)
    }

    func setCursorHighlightEnabled(_ enabled: Bool) {
        changeScreenOverlaySettings { $0.cursorHighlightEnabled = enabled }
    }

    func toggleCursorHideWhenIdle() {
        changeScreenOverlaySettings { $0.cursorHideWhenIdle.toggle() }
    }

    func setCursorHighlightSize(_ size: Double) {
        changeScreenOverlaySettings { $0.cursorHighlightSize = Self.clamp(size, to: ScreenOverlayLimits.cursorSize) }
    }

    func setCursorHighlightColor(_ color: BorderColor) {
        changeScreenOverlaySettings { $0.cursorHighlightColor = color }
    }

    func setCursorHighlightOpacity(_ opacity: Double) {
        changeScreenOverlaySettings { $0.cursorHighlightOpacity = Self.clamp(opacity, to: ScreenOverlayLimits.cursorOpacity) }
    }

    func toggleKeysOverlay() {
        if settings.keysOverlayEnabled {
            setKeysOverlayEnabled(false)
            return
        }
        if !KeysOverlayController.isAccessibilityTrusted {
            NSApp.activate(ignoringOtherApps: true)
            KeysOverlayController.requestAccessibility()
        }
        setKeysOverlayEnabled(true)
    }

    func setKeysOverlayEnabled(_ enabled: Bool) {
        changeScreenOverlaySettings { $0.keysOverlayEnabled = enabled }
    }

    func setKeysOverlaySize(_ size: Double) {
        changeScreenOverlaySettings { $0.keysOverlaySize = Self.clamp(size, to: ScreenOverlayLimits.keysSize) }
    }

    func setKeysOverlayHistory(_ count: Double) {
        let lower = Double(ScreenOverlayLimits.keysHistory.lowerBound)
        let upper = Double(ScreenOverlayLimits.keysHistory.upperBound)
        let clamped = Int(min(max(count.rounded(), lower), upper))
        changeScreenOverlaySettings { $0.keysOverlayHistory = clamped }
    }

    func setKeysOverlayColor(_ color: BorderColor) {
        changeScreenOverlaySettings { $0.keysOverlayColor = color }
    }

    func setKeysOverlayPosition(_ position: KeyOverlayPosition) {
        changeScreenOverlaySettings { $0.keysOverlayPosition = position }
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private func changeScreenOverlaySettings(_ change: (inout AppSettings) -> Void) {
        var updated = settings
        change(&updated)
        guard updated != settings else { return }
        settings = updated
        saveSoon()
        applyScreenOverlays()
    }

    func toggleMirror() {
        settings.isMirrored.toggle()
        saveSoon()
        applyOverlaySettings()
    }

    func toggleAlwaysOnTop() {
        settings.isAlwaysOnTop.toggle()
        saveSoon()
        applyOverlaySettings()
    }

    func selectCamera(id: String) {
        let wasAndroid = settings.sourceKind == .android
        settings.sourceKind = .camera
        settings.cameraID = id
        saveSoon()

        if wasAndroid {
            androidRetry?.cancel()
            android.stop()
            overlay?.setStatus(nil)
        }
        // A stopped session (or the same camera that is not running) has to be
        // started again, not just switched to.
        isSwitchingCamera = false
        ensureCameraRunning(preferredID: id)
    }

    func setResolution(_ resolution: CameraResolution) {
        guard resolution != settings.resolution else { return }
        settings.resolution = resolution
        saveSoon()
        camera.setResolution(resolution) { [weak self] result in
            guard let self else { return }

            switch result {
            case .success(let info):
                self.handleCameraInfo(info)
            case .failure(let error):
                self.showError(error)
            }
        }
    }

    func setFrameRate(_ frameRate: FrameRate) {
        guard frameRate != settings.frameRate else { return }
        settings.frameRate = frameRate
        saveSoon()
        camera.setFrameRate(frameRate) { [weak self] result in
            guard let self else { return }

            switch result {
            case .success(let info):
                self.handleCameraInfo(info)
            case .failure(let error):
                self.showError(error)
            }
        }
    }

    func resetPosition() {
        guard let overlay else { return }
        let size = OverlayGeometry.size(for: settings, cameraAspect: cameraAspect)
        guard let screen = overlay.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let origin = OverlayGeometry.centeredOrigin(for: size, on: screen)
        let frame = OverlayGeometry.clampedFrame(NSRect(origin: origin, size: size), to: screen)
        overlay.setFrame(frame)
        settings.setOrigin(frame.origin)
        saveSoon()
    }

    func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Android webcam

    var androidStatus: AndroidManager.Status { android.status }
    var androidDevices: [AndroidDevice] { android.devices }
    var androidCameras: [AndroidCamera] { android.cameras }
    var activeSource: SourceKind { settings.sourceKind }

    func androidSizes(for cameraID: Int?) -> [AndroidSize] {
        android.availableSizes(for: cameraID)
    }

    func showAndroidHelp() {
        let retry: () -> Void = { [weak self] in
            self?.android.refresh()
        }
        switch android.status {
        case .noAdb:
            AndroidInstructions.present(.adb, onRetry: retry)
        case .unauthorized:
            AndroidInstructions.present(.unauthorized, onRetry: retry)
        default:
            AndroidInstructions.present(.device, onRetry: retry)
        }
    }

    func selectAndroidDevice(_ serial: String) {
        settings.sourceKind = .android
        settings.androidSerial = serial
        saveSoon()
        camera.stop()
        startAndroid()
    }

    func selectAndroidCamera(id: Int?) {
        guard settings.androidCameraID != id else { return }
        settings.sourceKind = .android
        settings.androidCameraID = id
        saveSoon()
        restartAndroid()
    }

    func setAndroidSize(_ size: AndroidSize) {
        guard settings.androidWidth != size.width || settings.androidHeight != size.height else { return }
        settings.androidWidth = size.width
        settings.androidHeight = size.height
        saveSoon()
        restartAndroid()
    }

    func setAndroidFrameRate(_ rate: Int) {
        guard settings.androidFrameRate != rate else { return }
        settings.sourceKind = .android
        settings.androidFrameRate = rate
        saveSoon()
        restartAndroid()
    }

    private func restartAndroid() {
        guard settings.sourceKind == .android else { return }
        startAndroid()
    }

    private func startAndroid() {
        guard let serial = settings.androidSerial
            ?? android.devices.first(where: { $0.isReady })?.serial
        else {
            android.refresh()
            // Keep something on screen that explains the wait.
            showAndroidOverlay(status: L10n.s("No connection", "Sin conexión"))
            return
        }
        camera.stop()

        let requested = AndroidSize(width: settings.androidWidth, height: settings.androidHeight)
        let sizes = android.availableSizes(for: settings.androidCameraID)
        let size = sizes.contains(requested)
            ? requested
            : (sizes.first(where: { $0.width <= requested.width }) ?? sizes.last ?? requested)

        let supported = android.cameras.first { $0.id == settings.androidCameraID }?.frameRates ?? []
        let rate = supported.isEmpty || supported.contains(settings.androidFrameRate)
            ? settings.androidFrameRate
            : (supported.first(where: { $0 <= settings.androidFrameRate }) ?? supported.first ?? settings.androidFrameRate)

        android.start(
            serial: serial,
            cameraID: settings.androidCameraID,
            size: size,
            frameRate: rate)
    }

    private func maybeStartAndroid() {
        guard settings.sourceKind == .android, wantsOverlayVisible else { return }
        switch android.status {
        case .streaming, .connecting: return
        default: break
        }
        startAndroid()
    }

    private func ensureSourceRunning() {
        settings.sourceKind == .android ? startAndroid() : ensureCameraRunning()
    }

    private func handleAndroidStatus(_ status: AndroidManager.Status) {
        switch status {
        case .streaming:
            if let serial = android.activeSerial {
                settings.androidSerial = serial
                saveSoon()
            }
            hasAndroidStreamed = true
            if let camera = android.cameras.first(where: { $0.id == settings.androidCameraID })
                ?? android.cameras.first {
                androidFacing = camera.facing
            }
            naturalAspect = CGSize(
                width: CGFloat(max(settings.androidWidth, 16)),
                height: CGFloat(max(settings.androidHeight, 9)))
            androidRetry?.cancel()
            showAndroidOverlay()
            applyOrientationForCurrentSource()
        case .connecting:
            overlay?.setStatus(hasAndroidStreamed
                ? L10n.s("Switching camera…", "Cambiando de cámara…")
                : L10n.s("Connecting…", "Conectando…"))
        case .disconnected, .failed:
            showNoConnection()
            scheduleAndroidRetry()
        case .noAdb, .noDevice, .unauthorized:
            showNoConnection()
            scheduleAndroidRetry()
        case .idle:
            break
        }
    }

    private func scheduleAndroidRetry() {
        androidRetry?.cancel()
        guard settings.sourceKind == .android else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.settings.sourceKind == .android else { return }
            self.android.refresh()
        }
        androidRetry = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: item)
    }

    /// Keeps something on screen that explains the wait, even before the first
    /// frame arrives (or when the phone that was remembered is not plugged in).
    private func showNoConnection() {
        let text = L10n.s("No connection", "Sin conexión")
        if overlay == nil {
            showAndroidOverlay(status: text)
        } else {
            overlay?.setStatus(text)
        }
    }

    private func showAndroidOverlay(status: String? = nil) {
        naturalAspect = CGSize(
            width: CGFloat(max(settings.androidWidth, 16)),
            height: CGFloat(max(settings.androidHeight, 9)))
        let source = OverlayVideoSource.android(android.displayLayer)
        if let overlay {
            overlay.setSource(source)
            overlay.setStatus(status)
            updateGeometry(keepCenter: true)
            applyOverlaySettings()
        } else {
            createOverlay(source: source)
            overlay?.setStatus(status)
        }
        overlay?.show()
        setOverlayVisible(true)
    }

    // MARK: - Full screen

    func toggleFullScreen() {
        isFullScreen ? exitFullScreen() : enterFullScreen()
    }

    private func enterFullScreen() {
        guard let overlay,
              let screen = overlay.screen ?? NSScreen.main ?? NSScreen.screens.first
        else { return }
        frameBeforeFullScreen = overlay.windowFrame
        isFullScreen = true
        overlay.setFullScreen(true)
        overlay.setFrame(screen.frame, fullScreen: true)
        overlay.show()
        setOverlayVisible(true)
    }

    private func exitFullScreen() {
        guard let overlay, let frameBeforeFullScreen else { return }
        isFullScreen = false
        self.frameBeforeFullScreen = nil
        overlay.setFullScreen(false)
        let screen = OverlayGeometry.screen(for: frameBeforeFullScreen)
            ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        overlay.setFrame(OverlayGeometry.clampedFrame(frameBeforeFullScreen, to: screen))
        settings.setOrigin(frameBeforeFullScreen.origin)
        saveSoon()
    }

    /// The phone is held upright or sideways. scrcpy does not rotate its camera
    /// stream, so the picture is turned here and the shape follows.
    private func handleAndroidOrientation(_ rotation: Int) {
        androidRotation = rotation
        guard settings.orientation == .auto else { return }
        applyOrientationForCurrentSource()
    }

    func setOrientation(_ orientation: OverlayOrientation) {
        guard settings.orientation != orientation else { return }
        settings.orientation = orientation
        saveSoon()
        applyOrientationForCurrentSource()
    }

    private func applyOrientationForCurrentSource() {
        let portrait: Bool
        switch settings.orientation {
        case .portrait:
            portrait = true
        case .landscape:
            portrait = false
        case .auto:
            portrait = settings.sourceKind == .android
                && (androidRotation == 0 || androidRotation == 2)
        }
        applyOrientation(portrait: portrait)
    }

    private func applyOrientation(portrait: Bool) {
        // Only the phone stream has to be turned: scrcpy always sends it
        // landscape. The Mac camera is already upright, so portrait there just
        // crops the shape. Back and front phone sensors are mounted opposite.
        var degrees = 0
        if portrait, settings.sourceKind == .android {
            degrees = androidFacing == "front" ? 90 : -90
        }
        overlay?.setVideoRotation(degrees)

        guard !isFullScreen else { return }
        let base = naturalAspect
        let aspect = portrait ? CGSize(width: base.height, height: base.width) : base
        guard aspect != cameraAspect else { return }
        cameraAspect = aspect
        guard settings.shape.fixedAspect == nil else { return }
        updateGeometry(keepCenter: true)
    }

    /// Portrait or landscape, straight from the stream: scrcpy restarts the
    /// encoder when the phone rotates and announces the new frame size.
    private func handleAndroidDimensions(width: Int, height: Int) {
        guard settings.sourceKind == .android, width > 0, height > 0 else { return }
        naturalAspect = CGSize(width: CGFloat(width), height: CGFloat(height))
        applyOrientationForCurrentSource()
    }

    private func ensureCameraRunning(preferredID: String? = nil) {
        guard !isStartingCamera else { return }
        isStartingCamera = true
        androidRetry?.cancel()
        android.stop()

        camera.start(
            preferredCameraID: preferredID ?? settings.cameraID,
            resolution: settings.resolution,
            frameRate: settings.frameRate
        ) { [weak self] result in
            guard let self else { return }
            self.isStartingCamera = false

            switch result {
            case .success(let info):
                self.cameras = self.camera.devices
                self.handleCameraInfo(info)

                if self.wantsOverlayVisible, self.overlay != nil {
                    self.overlay?.show()
                    self.setOverlayVisible(true)
                } else {
                    self.overlay?.hide()
                    self.setOverlayVisible(false)
                    self.camera.stop()
                }
            case .failure(let error):
                self.overlay?.hide()
                self.setOverlayVisible(false)
                self.showError(error)
            }
        }
    }

    private func handleCameraInfo(_ info: CameraSessionInfo) {
        let previousAspect = cameraAspect
        cameraAspect = info.device.aspectRatio
        settings.cameraID = info.device.id
        // Resolution and frame rate are preferences: they stay as chosen even
        // when this camera can only deliver something lower.
        saveSoon()

        if overlay == nil {
            createOverlay(source: .camera(info.session))
            return
        }

        naturalAspect = info.device.aspectRatio
        overlay?.setSource(.camera(info.session))
        overlay?.setStatus(nil)
        applyOrientationForCurrentSource()

        if settings.shape.fixedAspect == nil, previousAspect != cameraAspect {
            updateGeometry(keepCenter: true)
        }
        applyOverlaySettings()
    }

    private func createOverlay(source: OverlayVideoSource) {
        let size = OverlayGeometry.size(for: settings, cameraAspect: cameraAspect)
        let savedFrame = settings.origin.map { NSRect(origin: $0, size: size) }
        let savedScreen = savedFrame.flatMap(OverlayGeometry.screen(for:))
        guard let screen = savedScreen ?? NSScreen.main ?? NSScreen.screens.first else { return }

        let origin = savedScreen != nil ? (settings.origin ?? OverlayGeometry.defaultOrigin(for: size, on: screen))
                                        : OverlayGeometry.defaultOrigin(for: size, on: screen)
        let frame = OverlayGeometry.clampedFrame(NSRect(origin: origin, size: size), to: screen)

        let controller = OverlayWindowController(
            source: source,
            settings: settings,
            frame: frame
        ) { [weak self] origin in
            self?.persistOrigin(origin)
        }
        controller.onContextMenu = { [weak self] in
            self?.menu.overlayContextMenu()
        }
        controller.onEscape = { [weak self] in
            self?.exitFullScreen()
        }
        controller.onResize = { [weak self] frame in
            guard let self else { return }
            self.settings.customWidth = Double(frame.width.rounded())
            self.settings.setOrigin(frame.origin)
            self.saveSoon()
        }

        overlay = controller
        settings.customWidth = Double(frame.width)
        settings.setOrigin(frame.origin)
        saveSoon()
        controller.apply(settings: settings)
    }

    private func updateGeometry(keepCenter: Bool) {
        guard let overlay else { return }
        let size = OverlayGeometry.size(for: settings, cameraAspect: cameraAspect)
        guard let screen = overlay.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }

        let current = overlay.windowFrame
        let origin: CGPoint
        if keepCenter, current.width > 0, current.height > 0 {
            origin = CGPoint(
                x: current.midX - size.width / 2,
                y: current.midY - size.height / 2
            )
        } else {
            origin = OverlayGeometry.defaultOrigin(for: size, on: screen)
        }

        let frame = OverlayGeometry.clampedFrame(NSRect(origin: origin, size: size), to: screen)
        overlay.setFrame(frame)
        settings.customWidth = Double(frame.width)
        settings.setOrigin(frame.origin)
        saveSoon()
    }

    private func applyOverlaySettings() {
        overlay?.apply(settings: settings)
        applyScreenOverlays()
    }

    private func applyScreenOverlays() {
        cursorHighlight?.update(settings: settings)
        keysOverlay?.update(settings: settings)
    }

    private func persistOrigin(_ origin: CGPoint) {
        guard settings.origin != origin else { return }
        settings.setOrigin(origin)
        saveSoon()
    }

    private func handleDevices(_ devices: [CameraDeviceInfo]) {
        cameras = devices
        guard settings.sourceKind == .camera else { return }

        if devices.isEmpty {
            if isOverlayVisible {
                hideOverlay()
                showError(CameraError.noCamera)
            }
            return
        }

        guard !isStartingCamera, !isSwitchingCamera,
              let activeID = camera.activeDeviceID,
              !devices.contains(where: { $0.id == activeID }),
              let first = devices.first
        else { return }

        selectCamera(id: first.id)
    }

    private func handleScreenChange() {
        guard let overlay else { return }
        let frame = overlay.windowFrame
        guard let screen = OverlayGeometry.screen(for: frame) ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let clamped = OverlayGeometry.clampedFrame(frame, to: screen)
        guard clamped != frame else { return }

        overlay.setFrame(clamped)
        settings.setOrigin(clamped.origin)
        saveSoon()
    }

    private func setOverlayVisible(_ visible: Bool) {
        guard isOverlayVisible != visible else { return }
        isOverlayVisible = visible
        menu.updateStatusIcon()
    }

    private func saveSoon() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.saveNow()
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: item)
    }

    private func saveNow() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        store.save(settings)
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = L10n.s("Camera Error", "Error de cámara")
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning

        if let cameraError = error as? CameraError, case .permissionDenied = cameraError {
            alert.addButton(withTitle: L10n.s("Open System Settings", "Abrir Ajustes del Sistema"))
            alert.addButton(withTitle: L10n.s("Cancel", "Cancelar"))
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                openCameraSettings()
            }
        } else {
            alert.addButton(withTitle: L10n.s("OK", "Aceptar"))
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    private func openCameraSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") else {
            return
        }
        NSWorkspace.shared.open(url)
    }
}
