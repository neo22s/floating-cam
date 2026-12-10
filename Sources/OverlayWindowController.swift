// Floating Camera — MIT License. See LICENSE.

import AppKit
import AVFoundation

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class OverlayWindowController: NSWindowController, NSWindowDelegate {
    private let overlayView: OverlayView
    private let onOriginChanged: (CGPoint) -> Void
    private var settings: AppSettings

    var onContextMenu: (() -> NSMenu?)?
    var onResize: ((NSRect) -> Void)?
    var onEscape: (() -> Void)?

    var windowFrame: NSRect {
        window?.frame.insetBy(dx: OverlayGeometry.resizeMargin, dy: OverlayGeometry.resizeMargin) ?? .zero
    }
    var screen: NSScreen? { window?.screen ?? NSScreen.main }

    init(
        source: OverlayVideoSource,
        settings: AppSettings,
        frame: NSRect,
        onOriginChanged: @escaping (CGPoint) -> Void
    ) {
        self.settings = settings
        self.onOriginChanged = onOriginChanged
        self.overlayView = OverlayView(source: source, settings: settings)

        let panel = OverlayPanel(
            contentRect: frame.insetBy(dx: -OverlayGeometry.resizeMargin, dy: -OverlayGeometry.resizeMargin),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        super.init(window: panel)

        panel.delegate = self
        panel.contentView = overlayView
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.acceptsMouseMovedEvents = true
        panel.level = settings.isAlwaysOnTop ? .floating : .normal
        panel.alphaValue = CGFloat(settings.opacity)
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]

        overlayView.onContextMenu = { [weak self] in
            self?.onContextMenu?()
        }
        overlayView.onEscape = { [weak self] in
            self?.onEscape?()
        }
        overlayView.onResizeEnded = { [weak self] in
            guard let self else { return }
            self.onResize?(self.windowFrame)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        window?.orderFrontRegardless()
    }

    func hide() {
        window?.orderOut(nil)
    }

    func setFullScreen(_ on: Bool) {
        overlayView.setFullScreen(on)
        if on {
            // Above the menu bar and the Dock, like a real full-screen viewer.
            window?.level = .screenSaver
            window?.makeKeyAndOrderFront(nil)
            window?.makeFirstResponder(overlayView)
        } else {
            window?.level = settings.isAlwaysOnTop ? .floating : .normal
        }
    }

    func setFrame(_ frame: NSRect, fullScreen: Bool) {
        if fullScreen {
            window?.setFrame(frame, display: true)
        } else {
            setFrame(frame)
        }
    }

    func setSource(_ source: OverlayVideoSource) {
        overlayView.setSource(source)
    }

    func setVideoRotation(_ degrees: Int) {
        overlayView.setVideoRotation(degrees)
    }

    func setStatus(_ text: String?) {
        overlayView.setStatus(text)
    }

    func setFrame(_ frame: NSRect) {
        window?.setFrame(frame.insetBy(dx: -OverlayGeometry.resizeMargin, dy: -OverlayGeometry.resizeMargin), display: true)
        window?.invalidateShadow()
    }

    func apply(settings: AppSettings) {
        let previous = self.settings
        self.settings = settings

        overlayView.setMirror(settings.isMirrored)

        if previous.shape != settings.shape
            || previous.borderWidth != settings.borderWidth
            || previous.borderColor != settings.borderColor
            || previous.cornerRadius != settings.cornerRadius
            || previous.zoom != settings.zoom {
            overlayView.update(settings: settings)
            window?.invalidateShadow()
        }

        if previous.opacity != settings.opacity {
            window?.alphaValue = CGFloat(settings.opacity)
        }

        if previous.isAlwaysOnTop != settings.isAlwaysOnTop {
            window?.level = settings.isAlwaysOnTop ? .floating : .normal
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard window != nil else { return }
        onOriginChanged(windowFrame.origin)
    }
}
