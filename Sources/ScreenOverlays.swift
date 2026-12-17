// Floating Camera — MIT License. See LICENSE.

import AppKit
import ApplicationServices
import QuartzCore

/// Borderless, click-through panel that floats above every app (including
/// full-screen spaces) without taking focus or intercepting the mouse.
final class HUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    static func make() -> HUDPanel {
        let panel = HUDPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isMovable = false
        panel.isReleasedWhenClosed = false
        panel.isRestorable = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .screenSaver
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .stationary,
            .fullScreenAuxiliary,
            .ignoresCycle
        ]
        panel.isExcludedFromWindowsMenu = true
        return panel
    }
}

/// Global + local monitor pair, created on demand and removed when disabled.
final class EventMonitorGroup {
    private let mask: NSEvent.EventTypeMask
    private let handler: (NSEvent) -> Void
    private var global: Any?
    private var local: Any?

    init(mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> Void) {
        self.mask = mask
        self.handler = handler
    }

    deinit {
        stop()
    }

    func start() {
        if global == nil {
            global = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] event in
                self?.handler(event)
            }
        }
        if local == nil {
            local = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
                self?.handler(event)
                return event
            }
        }
    }

    func stop() {
        if let global {
            NSEvent.removeMonitor(global)
            self.global = nil
        }
        if let local {
            NSEvent.removeMonitor(local)
            self.local = nil
        }
    }
}

// MARK: - Cursor highlight

private final class CursorHighlightView: NSView {
    static let padding: CGFloat = 14

    private let ringLayer = CAShapeLayer()
    private var diameter: CGFloat = 64
    private var color: NSColor = .white

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        ringLayer.lineJoin = .round
        ringLayer.allowsEdgeAntialiasing = true
        ringLayer.shadowColor = NSColor.black.cgColor
        ringLayer.shadowOpacity = 0.35
        ringLayer.shadowRadius = 4
        ringLayer.shadowOffset = CGSize(width: 0, height: -1)
        layer?.addSublayer(ringLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func apply(diameter: CGFloat, color: NSColor) {
        guard self.diameter != diameter || self.color != color || ringLayer.path == nil else { return }
        self.diameter = diameter
        self.color = color
        updateRing()
    }

    override func layout() {
        super.layout()
        updateRing()
    }

    func pulseClick() {
        guard bounds.width > 0 else { return }
        let animation = CAKeyframeAnimation(keyPath: "transform.scale")
        animation.values = [
            NSNumber(value: 1.0),
            NSNumber(value: 0.42),
            NSNumber(value: 1.10),
            NSNumber(value: 0.97),
            NSNumber(value: 1.0)
        ]
        animation.keyTimes = [0, 0.18, 0.55, 0.8, 1]
        animation.timingFunctions = [
            CAMediaTimingFunction(name: .easeIn),
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .easeInEaseOut),
            CAMediaTimingFunction(name: .easeOut)
        ]
        animation.duration = 0.5
        ringLayer.removeAnimation(forKey: "click")
        ringLayer.add(animation, forKey: "click")
    }

    private func updateRing() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ringLayer.frame = bounds
        let lineWidth = max(2, min(10, diameter * 0.06))
        let rect = bounds.insetBy(dx: Self.padding, dy: Self.padding)
        ringLayer.path = CGPath(ellipseIn: rect, transform: nil)
        ringLayer.lineWidth = lineWidth
        ringLayer.fillColor = color.withAlphaComponent(0.20).cgColor
        ringLayer.strokeColor = color.cgColor
        CATransaction.commit()
    }
}

final class CursorHighlightController {
    private static let idleDelay: CFTimeInterval = 1.2
    private static let mouseEvents: NSEvent.EventTypeMask = [
        .mouseMoved,
        .leftMouseDragged,
        .rightMouseDragged,
        .otherMouseDragged,
        .leftMouseDown,
        .rightMouseDown,
        .otherMouseDown
    ]

    private var settings: AppSettings
    private var panel: HUDPanel?
    private var highlightView: CursorHighlightView?
    private var monitors: EventMonitorGroup?
    private var lastOrigin: CGPoint?
    private var isShown = false
    private var isIdleHidden = false
    private var lastActivity: CFTimeInterval = 0
    private var idleWorkItem: DispatchWorkItem?
    private var idleToken: UInt64 = 0

    init(settings: AppSettings) {
        self.settings = settings
    }

    deinit {
        stop()
    }

    func update(settings: AppSettings) {
        let previous = self.settings
        self.settings = settings
        guard settings.cursorHighlightEnabled else {
            if previous.cursorHighlightEnabled { stop() }
            return
        }

        let panel = ensurePanel()
        let wasEnabled = previous.cursorHighlightEnabled
        if !wasEnabled || (!previous.cursorHideWhenIdle && settings.cursorHideWhenIdle) {
            lastActivity = CACurrentMediaTime()
        }
        if previous.cursorHideWhenIdle, !settings.cursorHideWhenIdle, isIdleHidden {
            isIdleHidden = false
            panel.orderFrontRegardless()
        }
        if !isShown {
            isShown = true
            isIdleHidden = false
            lastActivity = CACurrentMediaTime()
            panel.orderFrontRegardless()
        }
        updatePosition()
        applyStyle()
        ensureMonitoring()
        if settings.cursorHideWhenIdle {
            if !isIdleHidden { scheduleIdleHide() }
        } else {
            cancelIdleHide()
        }
    }

    func stop() {
        hide()
        panel?.orderOut(nil)
        panel = nil
        highlightView = nil
    }

    private func hide() {
        cancelIdleHide()
        removeMonitoring()
        lastOrigin = nil
        isIdleHidden = false
        if isShown {
            panel?.orderOut(nil)
            isShown = false
        }
    }

    private func ensureMonitoring() {
        if let monitors {
            monitors.start()
            return
        }
        let group = EventMonitorGroup(mask: Self.mouseEvents) { [weak self] event in
            self?.handleMouseEvent(event)
        }
        group.start()
        monitors = group
    }

    private func removeMonitoring() {
        monitors?.stop()
    }

    private func handleMouseEvent(_ event: NSEvent) {
        let isClick = event.type == .leftMouseDown
            || event.type == .rightMouseDown
            || event.type == .otherMouseDown
        let work: () -> Void = { [weak self] in
            guard let self, self.settings.cursorHighlightEnabled, self.isShown else { return }
            self.lastActivity = CACurrentMediaTime()
            if self.isIdleHidden {
                self.isIdleHidden = false
                self.updatePosition()
                self.panel?.orderFrontRegardless()
                if self.settings.cursorHideWhenIdle {
                    self.scheduleIdleHide()
                }
            } else {
                self.updatePosition()
            }
            if isClick {
                self.highlightView?.pulseClick()
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private func scheduleIdleHide() {
        idleWorkItem?.cancel()
        idleWorkItem = nil
        guard settings.cursorHighlightEnabled, settings.cursorHideWhenIdle,
              isShown, !isIdleHidden else { return }
        idleToken &+= 1
        let token = idleToken
        let elapsed = CACurrentMediaTime() - lastActivity
        let delay = max(0.05, Self.idleDelay - elapsed)
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.idleToken == token else { return }
            self.idleWorkItem = nil
            let elapsed = CACurrentMediaTime() - self.lastActivity
            if elapsed >= Self.idleDelay {
                self.isIdleHidden = true
                self.panel?.orderOut(nil)
            } else {
                self.scheduleIdleHide()
            }
        }
        idleWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelIdleHide() {
        idleToken &+= 1
        idleWorkItem?.cancel()
        idleWorkItem = nil
    }

    private func ensurePanel() -> HUDPanel {
        if let panel { return panel }
        let panel = HUDPanel.make()
        let view = CursorHighlightView(frame: .zero)
        panel.contentView = view
        self.panel = panel
        highlightView = view
        return panel
    }

    private func applyStyle() {
        guard let panel, let highlightView else { return }
        let opacity = min(
            max(settings.cursorHighlightOpacity, ScreenOverlayLimits.cursorOpacity.lowerBound),
            ScreenOverlayLimits.cursorOpacity.upperBound
        )
        if panel.alphaValue != CGFloat(opacity) {
            panel.alphaValue = CGFloat(opacity)
        }
        highlightView.apply(
            diameter: CGFloat(settings.cursorHighlightSize),
            color: settings.cursorHighlightColor.color
        )
    }

    private func updatePosition() {
        guard let panel else { return }
        let diameter = CGFloat(settings.cursorHighlightSize)
        let side = diameter + CursorHighlightView.padding * 2
        let mouse = NSEvent.mouseLocation
        let origin = CGPoint(
            x: (mouse.x - side / 2).rounded(),
            y: (mouse.y - side / 2).rounded()
        )
        if panel.frame.width != side || panel.frame.height != side {
            lastOrigin = origin
            panel.setFrame(
                NSRect(origin: origin, size: CGSize(width: side, height: side)),
                display: true
            )
        } else if origin != lastOrigin {
            lastOrigin = origin
            panel.setFrameOrigin(origin)
        }
    }
}

// MARK: - Key overlay

enum KeycapFormatter {
    static func modifierSymbols(_ flags: NSEvent.ModifierFlags) -> [String] {
        let flags = flags.intersection([.control, .option, .shift, .command])
        var symbols: [String] = []
        if flags.contains(.control) { symbols.append("⌃") }
        if flags.contains(.option) { symbols.append("⌥") }
        if flags.contains(.shift) { symbols.append("⇧") }
        if flags.contains(.command) { symbols.append("⌘") }
        return symbols
    }

    static func keyLabel(keyCode: UInt16, characters: String?) -> String {
        switch keyCode {
        case 36, 76: return "↩"
        case 48: return "⇥"
        case 49: return "␣"
        case 51: return "⌫"
        case 117: return "⌦"
        case 53: return "⎋"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 115: return "↖"
        case 119: return "↘"
        case 116: return "⇞"
        case 121: return "⇟"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        default:
            guard let characters else { return "" }
            let cleaned = characters
                .trimmingCharacters(in: .newlines)
                .replacingOccurrences(of: " ", with: "")
            guard !cleaned.isEmpty else { return "" }
            if cleaned.count == 1 {
                return cleaned.uppercased()
            }
            return cleaned
        }
    }

    static func labels(
        keyCode: UInt16,
        characters: String?,
        flags: NSEvent.ModifierFlags
    ) -> [String] {
        var result = modifierSymbols(flags)
        let key = keyLabel(keyCode: keyCode, characters: characters)
        if !key.isEmpty {
            result.append(key)
        }
        return result
    }
}

final class KeyHUDView: NSView {
    var groups: [[String]] = []
    var fontSize: CGFloat = 22
    var capColor: NSColor = .white

    override var isOpaque: Bool { false }
    override var isFlipped: Bool { true }

    private struct LabelLayout {
        let label: String
        let x: CGFloat
        let width: CGFloat
        let line: Int
    }

    private struct Layout {
        let labels: [LabelLayout]
        let boxSize: CGSize
    }

    private var font: NSFont {
        .systemFont(ofSize: fontSize, weight: .semibold)
    }

    private var lineHeight: CGFloat { ceil(fontSize * 1.5) }
    private var paddingX: CGFloat { ceil(fontSize * 0.55) }
    private var paddingY: CGFloat { ceil(fontSize * 0.40) }
    private var outerPadding: CGFloat { ceil(fontSize * 0.5) }

    private func labelWidth(_ label: String, font: NSFont) -> CGFloat {
        (label as NSString).size(withAttributes: [.font: font]).width
    }

    private func layout(maxWidth: CGFloat) -> Layout {
        guard groups.contains(where: { !$0.isEmpty }) else {
            return Layout(labels: [], boxSize: .zero)
        }
        let font = self.font
        let contentMax = max(1, maxWidth - outerPadding * 2 - paddingX * 2)
        var positions: [LabelLayout] = []
        var lineWidths: [CGFloat] = []
        var line = 0
        var x: CGFloat = 0

        for group in groups where !group.isEmpty {
            let widths = group.map { labelWidth($0, font: font) }
            let groupWidth = widths.reduce(0, +)
            if x > 0, x + groupWidth > contentMax {
                lineWidths.append(x)
                line += 1
                x = 0
            }
            for (index, label) in group.enumerated() {
                let width = widths[index]
                positions.append(LabelLayout(label: label, x: x, width: width, line: line))
                x += width
            }
        }
        lineWidths.append(x)

        let boxWidth = (lineWidths.max() ?? 0) + paddingX * 2
        let boxHeight = lineHeight * CGFloat(line + 1) + paddingY * 2
        return Layout(
            labels: positions,
            boxSize: CGSize(width: ceil(boxWidth), height: ceil(boxHeight))
        )
    }

    func preferredSize(maxWidth: CGFloat = .greatestFiniteMagnitude) -> CGSize {
        let layout = layout(maxWidth: maxWidth)
        guard layout.boxSize.width > 0 else { return .zero }
        return CGSize(
            width: layout.boxSize.width + outerPadding * 2,
            height: layout.boxSize.height + outerPadding * 2
        )
    }

    static func contrastColor(for color: NSColor) -> NSColor {
        guard let rgb = color.usingColorSpace(.sRGB) ?? color.usingColorSpace(.deviceRGB) else {
            return .white
        }
        let luminance = 0.299 * rgb.redComponent
            + 0.587 * rgb.greenComponent
            + 0.114 * rgb.blueComponent
        return luminance > 0.6 ? NSColor.black.withAlphaComponent(0.9) : .white
    }

    override func draw(_ dirtyRect: NSRect) {
        let layout = layout(maxWidth: bounds.width)
        guard !layout.labels.isEmpty else { return }
        let boxRect = bounds.insetBy(dx: outerPadding, dy: outerPadding)
        let radius = min(boxRect.height / 2, fontSize * 0.75)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.shadowBlurRadius = max(2, fontSize * 0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -max(1, fontSize * 0.08))
        shadow.set()
        let boxPath = NSBezierPath(roundedRect: boxRect, xRadius: radius, yRadius: radius)
        capColor.setFill()
        boxPath.fill()
        NSGraphicsContext.restoreGraphicsState()

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: Self.contrastColor(for: capColor)
        ]
        for item in layout.labels {
            let textHeight = ceil((item.label as NSString).size(withAttributes: [.font: font]).height)
            let y = boxRect.minY + paddingY
                + CGFloat(item.line) * lineHeight
                + (lineHeight - textHeight) / 2
            let rect = NSRect(
                x: boxRect.minX + paddingX + item.x,
                y: y,
                width: item.width + ceil(fontSize),
                height: textHeight
            )
            (item.label as NSString).draw(in: rect, withAttributes: attributes)
        }
    }
}

final class KeysOverlayController {
    static let hideDelay: TimeInterval = 1.8

    static var isAccessibilityTrusted: Bool { AXIsProcessTrusted() }

    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Where the HUD lives. Defaults to the primary display; the app can point
    /// it at the display the camera overlay is on.
    var screenProvider: (() -> NSScreen?)?

    private var settings: AppSettings
    private var panel: HUDPanel?
    private var hudView = KeyHUDView(frame: .zero)
    private var monitors: EventMonitorGroup?
    private var hideWorkItem: DispatchWorkItem?
    private var history: [[String]] = []
    private var pendingModifiers: [String] = []
    private var isShown = false
    private var lastTrusted: Bool
    private var permissionTimer: Timer?

    init(settings: AppSettings) {
        self.settings = settings
        self.lastTrusted = KeysOverlayController.isAccessibilityTrusted
    }

    deinit {
        stop()
    }

    func update(settings: AppSettings) {
        let previous = self.settings
        self.settings = settings
        guard settings.keysOverlayEnabled else {
            if previous.keysOverlayEnabled { stop() }
            return
        }

        if !previous.keysOverlayEnabled {
            history = []
            pendingModifiers = []
            hudView.groups = []
        }
        let trusted = Self.isAccessibilityTrusted
        if trusted != lastTrusted {
            lastTrusted = trusted
            removeMonitoring()
        }
        startMonitoring()
        if trusted {
            stopPermissionWatch()
        } else {
            startPermissionWatch()
        }
        if isShown,
           previous.keysOverlaySize != settings.keysOverlaySize
            || previous.keysOverlayColor != settings.keysOverlayColor
            || previous.keysOverlayPosition != settings.keysOverlayPosition
            || previous.keysOverlayHistory != settings.keysOverlayHistory {
            if previous.keysOverlayHistory != settings.keysOverlayHistory {
                trimHistory()
                renderCurrent()
            } else {
                applyStyle()
                layoutPanel()
            }
        }
    }

    func stop() {
        stopPermissionWatch()
        removeMonitoring()
        hide()
        panel?.orderOut(nil)
        panel = nil
    }

    private func ensurePanel() -> HUDPanel {
        if let panel { return panel }
        hudView = KeyHUDView(frame: .zero)
        let panel = HUDPanel.make()
        panel.contentView = hudView
        self.panel = panel
        return panel
    }

    /// macOS grants Accessibility per code signature. When the permission
    /// changes, rebuild the monitors so key events start flowing right away.
    func refreshAccessibilityState() {
        let trusted = Self.isAccessibilityTrusted
        guard trusted != lastTrusted else { return }
        lastTrusted = trusted
        stopPermissionWatch()
        guard settings.keysOverlayEnabled else { return }
        removeMonitoring()
        startMonitoring()
        if !trusted { startPermissionWatch() }
    }

    /// While Accessibility is missing, check once in a while so granting it in
    /// System Settings takes effect without reopening the app. Stops as soon as
    /// the permission is there (or the feature is off).
    private func startPermissionWatch() {
        guard settings.keysOverlayEnabled, permissionTimer == nil else { return }
        let timer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard Self.isAccessibilityTrusted != self.lastTrusted else { return }
            self.refreshAccessibilityState()
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    private func stopPermissionWatch() {
        permissionTimer?.invalidate()
        permissionTimer = nil
    }

    private func startMonitoring() {
        if let monitors {
            monitors.start()
            return
        }
        let group = EventMonitorGroup(mask: [.keyDown, .flagsChanged]) { [weak self] event in
            self?.handle(event)
        }
        group.start()
        monitors = group
    }

    private func removeMonitoring() {
        monitors?.stop()
    }

    private func handle(_ event: NSEvent) {
        let type = event.type
        let keyCode = event.keyCode
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        let characters = event.charactersIgnoringModifiers
        let isRepeat = event.isARepeat
        let work: () -> Void = { [weak self] in
            self?.process(
                type: type,
                keyCode: keyCode,
                flags: flags,
                characters: characters,
                isRepeat: isRepeat
            )
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private func process(
        type: NSEvent.EventType,
        keyCode: UInt16,
        flags: NSEvent.ModifierFlags,
        characters: String?,
        isRepeat: Bool
    ) {
        guard settings.keysOverlayEnabled else { return }
        switch type {
        case .keyDown:
            guard !isRepeat else { return }
            let labels = KeycapFormatter.labels(
                keyCode: keyCode,
                characters: characters,
                flags: flags
            )
            guard !labels.isEmpty else { return }
            history.append(labels)
            trimHistory()
            pendingModifiers = []
            renderCurrent()
            scheduleHide()
        case .flagsChanged:
            let symbols = KeycapFormatter.modifierSymbols(flags)
            if symbols.isEmpty {
                guard !pendingModifiers.isEmpty else { return }
                pendingModifiers = []
                if history.isEmpty {
                    hide()
                } else {
                    renderCurrent()
                    scheduleHide()
                }
            } else {
                pendingModifiers = symbols
                renderCurrent()
                hideWorkItem?.cancel()
                hideWorkItem = nil
            }
        default:
            break
        }
    }

    private func trimHistory() {
        let limit = min(
            max(settings.keysOverlayHistory, ScreenOverlayLimits.keysHistory.lowerBound),
            ScreenOverlayLimits.keysHistory.upperBound
        )
        if history.count > limit {
            history.removeFirst(history.count - limit)
        }
    }

    private func applyStyle() {
        hudView.fontSize = CGFloat(settings.keysOverlaySize)
        hudView.capColor = settings.keysOverlayColor.color
        hudView.needsDisplay = true
    }

    private func layoutPanel() {
        guard let panel else { return }
        let screen = screenProvider?() ?? NSScreen.screens.first ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 32
        let size = hudView.preferredSize(
            maxWidth: max(160, visibleFrame.width - margin * 2)
        )
        guard size.width > 0, size.height > 0 else { return }
        let origin = settings.keysOverlayPosition.origin(
            for: size,
            in: visibleFrame,
            margin: margin
        )
        let frame = NSRect(origin: origin, size: size)
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
        hudView.needsDisplay = true
    }

    private func renderCurrent() {
        let groups = history + (pendingModifiers.isEmpty ? [] : [pendingModifiers])
        guard !groups.isEmpty else {
            hide()
            return
        }
        let panel = ensurePanel()
        hudView.groups = groups
        applyStyle()
        layoutPanel()
        if !isShown {
            panel.orderFrontRegardless()
            isShown = true
        }
    }

    private func scheduleHide() {
        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hideWorkItem = nil
            self.hide()
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hideDelay, execute: item)
    }

    private func hide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        history.removeAll(keepingCapacity: false)
        pendingModifiers = []
        hudView.groups = []
        if isShown {
            panel?.orderOut(nil)
            isShown = false
        }
    }
}
