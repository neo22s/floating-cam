// Floating Camera — MIT License. See LICENSE.

import AppKit

final class MenuSliderView: NSView {
    private let titleLabel: NSTextField
    private let valueLabel = NSTextField(labelWithString: "")
    private let slider: NSSlider
    private let suffix: String

    var onChange: ((Double) -> Void)?

    var isEnabled: Bool {
        get { slider.isEnabled }
        set {
            slider.isEnabled = newValue
            titleLabel.textColor = newValue ? .labelColor : .disabledControlTextColor
            valueLabel.textColor = newValue ? .secondaryLabelColor : .disabledControlTextColor
        }
    }

    init(title: String, suffix: String, minimum: Double = 0, maximum: Double = 100) {
        self.suffix = suffix
        self.titleLabel = NSTextField(labelWithString: title)
        self.slider = NSSlider(value: minimum, minValue: minimum, maxValue: maximum, target: nil, action: nil)
        super.init(frame: NSRect(x: 0, y: 0, width: 280, height: 30))

        titleLabel.font = .systemFont(ofSize: 12)
        titleLabel.textColor = .labelColor
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        valueLabel.alignment = .right

        slider.controlSize = .small
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(sliderChanged)
        slider.setAccessibilityLabel(title)

        addSubview(titleLabel)
        addSubview(slider)
        addSubview(valueLabel)
        updateValueLabel()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setValue(_ value: Double) {
        slider.doubleValue = min(max(value, slider.minValue), slider.maxValue)
        updateValueLabel()
    }

    func setTitle(_ title: String) {
        titleLabel.stringValue = title
        slider.setAccessibilityLabel(title)
    }

    override func layout() {
        super.layout()
        let labelY = (bounds.height - 16) / 2
        titleLabel.frame = NSRect(x: 10, y: labelY, width: 110, height: 16)
        slider.frame = NSRect(x: 126, y: (bounds.height - 20) / 2, width: 112, height: 20)
        valueLabel.frame = NSRect(x: 244, y: labelY, width: 32, height: 16)
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        updateValueLabel()
        onChange?(sender.doubleValue)
    }

    private func updateValueLabel() {
        valueLabel.stringValue = "\(Int(slider.doubleValue.rounded()))\(suffix)"
    }
}

final class MenuController: NSObject, NSMenuDelegate {
    private weak var app: AppController?
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()

    private let toggleItem = NSMenuItem()
    private let opacityItem = NSMenuItem()
    private let radiusItem = NSMenuItem()
    private let zoomItem = NSMenuItem()
    private let opacitySlider = MenuSliderView(title: "Opacity", suffix: "%", minimum: 10)
    private let radiusSlider = MenuSliderView(title: "Rounding", suffix: "")
    private let zoomSlider = MenuSliderView(title: "Zoom", suffix: "%", minimum: 100, maximum: 300)
    private let sizeSlider = MenuSliderView(title: "Size", suffix: "", minimum: 160, maximum: 800)

    private let shapeItem = NSMenuItem(title: "Shape", action: nil, keyEquivalent: "")
    private let sizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
    private let cameraItem = NSMenuItem(title: "Camera", action: nil, keyEquivalent: "")
    private let resolutionItem = NSMenuItem(title: "Resolution", action: nil, keyEquivalent: "")
    private let frameRateItem = NSMenuItem(title: "Frame Rate", action: nil, keyEquivalent: "")
    private let borderItem = NSMenuItem(title: "Border", action: nil, keyEquivalent: "")
    private let advancedItem = NSMenuItem(title: "Advanced", action: nil, keyEquivalent: "")
    private let orientationItem = NSMenuItem(title: "Orientation", action: nil, keyEquivalent: "")
    private let fullScreenItem = NSMenuItem(title: "Full Screen", action: nil, keyEquivalent: "")
    private let mirrorItem = NSMenuItem(title: "Mirror", action: nil, keyEquivalent: "")
    private let alwaysOnTopItem = NSMenuItem(title: "Always on Top", action: nil, keyEquivalent: "")
    private let resetItem = NSMenuItem(title: "Reset Position", action: nil, keyEquivalent: "")
    private let updateItem = NSMenuItem(title: "Check for Updates…", action: nil, keyEquivalent: "")
    private let aboutItem = NSMenuItem(title: "About Floating Camera…", action: nil, keyEquivalent: "")
    private let languageItem = NSMenuItem(title: "Language", action: nil, keyEquivalent: "")
    private let quitItem = NSMenuItem(title: "Quit", action: nil, keyEquivalent: "q")
    private let colorItem = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")

    private let cursorItem = NSMenuItem(title: "Cursor", action: nil, keyEquivalent: "")
    private let cursorMenu = NSMenu(title: "Cursor")
    private let cursorToggleItem = NSMenuItem(title: "Show Cursor Highlight", action: nil, keyEquivalent: "")
    private let cursorIdleItem = NSMenuItem(title: "Hide when Idle", action: nil, keyEquivalent: "")
    private let cursorSizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
    private let cursorOpacityItem = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
    private let cursorColorItem = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")
    private let cursorColorMenu = NSMenu(title: "Color")
    private let cursorSizeSlider = MenuSliderView(
        title: "Size", suffix: "",
        minimum: ScreenOverlayLimits.cursorSize.lowerBound,
        maximum: ScreenOverlayLimits.cursorSize.upperBound
    )
    private let cursorOpacitySlider = MenuSliderView(
        title: "Opacity", suffix: "%",
        minimum: ScreenOverlayLimits.cursorOpacity.lowerBound * 100,
        maximum: ScreenOverlayLimits.cursorOpacity.upperBound * 100
    )

    private let keysItem = NSMenuItem(title: "Keys", action: nil, keyEquivalent: "")
    private let keysMenu = NSMenu(title: "Keys")
    private let keysToggleItem = NSMenuItem(title: "Show Keys", action: nil, keyEquivalent: "")
    private let keysPermissionItem = NSMenuItem(title: "Allow Accessibility…", action: nil, keyEquivalent: "")
    private let keysSizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
    private let keysHistoryItem = NSMenuItem(title: "History", action: nil, keyEquivalent: "")
    private let keysColorItem = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")
    private let keysColorMenu = NSMenu(title: "Color")
    private let keysPositionItem = NSMenuItem(title: "Position", action: nil, keyEquivalent: "")
    private let keysPositionMenu = NSMenu(title: "Position")
    private let keysSizeSlider = MenuSliderView(
        title: "Size", suffix: "",
        minimum: ScreenOverlayLimits.keysSize.lowerBound,
        maximum: ScreenOverlayLimits.keysSize.upperBound
    )
    private let keysHistorySlider = MenuSliderView(
        title: "History", suffix: "",
        minimum: Double(ScreenOverlayLimits.keysHistory.lowerBound),
        maximum: Double(ScreenOverlayLimits.keysHistory.upperBound)
    )

    private let shapeMenu = NSMenu(title: "Shape")
    private let cameraMenu = NSMenu(title: "Camera")
    private let orientationMenu = NSMenu(title: "Orientation")
    private let resolutionMenu = NSMenu(title: "Resolution")
    private let frameRateMenu = NSMenu(title: "Frame Rate")
    private let borderMenu = NSMenu(title: "Border")
    private let colorMenu = NSMenu(title: "Color")
    private let advancedMenu = NSMenu(title: "Advanced")
    private let languageMenu = NSMenu(title: "Language")

    init(app: AppController) {
        self.app = app
        super.init()
        build()
    }

    func present() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.imagePosition = .imageOnly
        item.menu = menu
        statusItem = item
        menu.delegate = self
        updateStatusIcon()
    }

    func updateStatusIcon() {
        guard let app else { return }
        let symbol = app.isOverlayVisible ? "camera.aperture" : "video.slash"
        let configuration = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
        let name = L10n.s("Floating Camera", "Cámara flotante")
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
            .withSymbolConfiguration(configuration)
        image?.isTemplate = true
        statusItem?.button?.image = image
        let state = app.isOverlayVisible
            ? L10n.s("visible", "visible")
            : L10n.s("hidden", "oculta")
        statusItem?.button?.toolTip = "\(name) — \(state)"
    }

    func menuWillOpen(_ menu: NSMenu) {
        app?.refreshCameraList()
        app?.refreshAccessibilityState()
        refresh()
    }

    func overlayContextMenu() -> NSMenu {
        let menu = NSMenu()
        let hide = NSMenuItem(
            title: L10n.s("Hide Camera", "Ocultar cámara"),
            action: #selector(hideOverlayFromContext),
            keyEquivalent: ""
        )
        hide.target = self
        menu.addItem(hide)

        let reset = NSMenuItem(
            title: L10n.s("Reset Position", "Restablecer posición"),
            action: #selector(resetPosition),
            keyEquivalent: ""
        )
        reset.target = self
        menu.addItem(reset)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: L10n.s("Quit Floating Camera", "Salir de Floating Camera"),
            action: #selector(quit),
            keyEquivalent: ""
        )
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    func refresh() {
        guard let app else { return }
        let settings = app.settings
        applyLanguage()

        toggleItem.title = app.isOverlayVisible
            ? L10n.s("Hide Camera  ⌃⌥H", "Ocultar cámara  ⌃⌥H")
            : L10n.s("Show Camera  ⌃⌥H", "Mostrar cámara  ⌃⌥H")

        opacityItem.isEnabled = true
        radiusItem.isEnabled = true
        zoomItem.isEnabled = true
        opacitySlider.setValue(settings.opacity * 100)
        radiusSlider.setValue(settings.cornerRadius)
        zoomSlider.setValue(settings.zoom * 100)
        radiusItem.isHidden = !settings.shape.allowsCornerRadius
        radiusSlider.isEnabled = settings.shape.allowsCornerRadius

        for item in shapeMenu.items {
            guard let raw = item.representedObject as? String,
                  let shape = OverlayShape(rawValue: raw)
            else { continue }
            item.state = shape == settings.shape ? .on : .off
        }

        sizeItem.isEnabled = true
        sizeSlider.setValue(settings.customWidth)

        rebuildResolutionMenu(app)
        rebuildFrameRateMenu(app)

        for item in borderMenu.items where item.action == #selector(selectBorderWidth(_:)) {
            item.state = item.tag == settings.borderWidth.rawValue ? .on : .off
        }

        refreshColorMenu(colorMenu, selected: settings.borderColor)
        refreshColorMenu(cursorColorMenu, selected: settings.cursorHighlightColor)
        refreshColorMenu(keysColorMenu, selected: settings.keysOverlayColor)

        cursorToggleItem.state = settings.cursorHighlightEnabled ? .on : .off
        cursorIdleItem.state = settings.cursorHideWhenIdle ? .on : .off
        cursorSizeSlider.setValue(settings.cursorHighlightSize)
        cursorOpacitySlider.setValue(settings.cursorHighlightOpacity * 100)
        cursorItem.image = swatch(settings.cursorHighlightColor.color)

        keysToggleItem.state = settings.keysOverlayEnabled ? .on : .off
        keysPermissionItem.isHidden = KeysOverlayController.isAccessibilityTrusted
        keysSizeSlider.setValue(settings.keysOverlaySize)
        keysHistorySlider.setValue(Double(settings.keysOverlayHistory))
        keysItem.image = swatch(settings.keysOverlayColor.color)
        for item in keysPositionMenu.items {
            guard let raw = item.representedObject as? String,
                  let position = KeyOverlayPosition(rawValue: raw)
            else { continue }
            item.state = position == settings.keysOverlayPosition ? .on : .off
        }

        for item in languageMenu.items {
            guard let raw = item.representedObject as? String,
                  let language = AppLanguage(rawValue: raw)
            else { continue }
            item.state = language == settings.language ? .on : .off
        }

        borderItem.image = swatch(settings.borderColor.color)
        mirrorItem.state = settings.isMirrored ? .on : .off
        alwaysOnTopItem.state = settings.isAlwaysOnTop ? .on : .off

        rebuildCameraMenu(devices: app.cameras, activeID: app.activeCameraID)

        for item in orientationMenu.items {
            guard let raw = item.representedObject as? String,
                  let orientation = OverlayOrientation(rawValue: raw)
            else { continue }
            item.state = orientation == settings.orientation ? .on : .off
        }
        updateStatusIcon()
    }

    private func applyLanguage() {
        cameraItem.title = L10n.s("Camera", "Cámara")
        shapeItem.title = L10n.s("Shape", "Forma")
        borderItem.title = L10n.s("Border", "Borde")
        advancedItem.title = L10n.s("Advanced", "Avanzado")
        opacityItem.title = L10n.s("Opacity", "Opacidad")
        radiusItem.title = L10n.s("Rounding", "Redondeo")
        zoomItem.title = L10n.s("Zoom", "Zoom")
        sizeItem.title = L10n.s("Size", "Tamaño")
        resolutionItem.title = L10n.s("Resolution", "Resolución")
        frameRateItem.title = L10n.s("Frame Rate", "FPS")
        orientationItem.title = L10n.s("Orientation", "Orientación")
        orientationMenu.title = orientationItem.title
        fullScreenItem.title = L10n.s("Full Screen  ⌃⌥F", "Pantalla completa  ⌃⌥F")
        mirrorItem.title = L10n.s("Mirror", "Espejo")
        alwaysOnTopItem.title = L10n.s("Always on Top", "Siempre encima")
        resetItem.title = L10n.s("Reset Position", "Restablecer posición")
        updateItem.title = L10n.s("Check for Updates…", "Buscar actualizaciones…")
        aboutItem.title = L10n.s("About Floating Camera…", "Acerca de Floating Camera…")
        languageItem.title = L10n.s("Language", "Idioma")
        quitItem.title = L10n.s("Quit", "Salir")
        colorItem.title = L10n.s("Color", "Color")

        cursorItem.title = L10n.s("Cursor", "Cursor")
        cursorMenu.title = cursorItem.title
        cursorToggleItem.title = L10n.s("Show Cursor Highlight", "Mostrar resaltado del cursor")
        cursorIdleItem.title = L10n.s("Hide when Idle", "Ocultar si está quieto")
        cursorSizeItem.title = L10n.s("Size", "Tamaño")
        cursorOpacityItem.title = L10n.s("Opacity", "Opacidad")
        cursorColorItem.title = L10n.s("Color", "Color")
        cursorColorMenu.title = cursorColorItem.title
        keysItem.title = L10n.s("Keys", "Teclas")
        keysMenu.title = keysItem.title
        keysToggleItem.title = L10n.s("Show Keys", "Mostrar teclas")
        keysPermissionItem.title = L10n.s("Allow Accessibility…", "Permitir Accesibilidad…")
        keysSizeItem.title = L10n.s("Size", "Tamaño")
        keysHistoryItem.title = L10n.s("History", "Historial")
        keysColorItem.title = L10n.s("Color", "Color")
        keysColorMenu.title = keysColorItem.title
        keysPositionItem.title = L10n.s("Position", "Posición")
        keysPositionMenu.title = keysPositionItem.title

        opacitySlider.setTitle(opacityItem.title)
        radiusSlider.setTitle(radiusItem.title)
        zoomSlider.setTitle(zoomItem.title)
        sizeSlider.setTitle(sizeItem.title)
        cursorSizeSlider.setTitle(cursorSizeItem.title)
        cursorOpacitySlider.setTitle(cursorOpacityItem.title)
        keysSizeSlider.setTitle(keysSizeItem.title)
        keysHistorySlider.setTitle(keysHistoryItem.title)

        shapeMenu.title = shapeItem.title
        cameraMenu.title = cameraItem.title
        resolutionMenu.title = resolutionItem.title
        frameRateMenu.title = frameRateItem.title
        borderMenu.title = borderItem.title
        colorMenu.title = colorItem.title
        advancedMenu.title = advancedItem.title
        languageMenu.title = languageItem.title

        for item in shapeMenu.items {
            guard let raw = item.representedObject as? String,
                  let shape = OverlayShape(rawValue: raw)
            else { continue }
            item.title = shape.title
        }
        for item in borderMenu.items where item.action == #selector(selectBorderWidth(_:)) {
            guard let width = BorderWidth(rawValue: item.tag) else { continue }
            item.title = width.detail.isEmpty ? width.title : "\(width.title)  (\(width.detail))"
        }
        localizeColorMenu(colorMenu)
        localizeColorMenu(cursorColorMenu)
        localizeColorMenu(keysColorMenu)
        for item in keysPositionMenu.items {
            guard let raw = item.representedObject as? String,
                  let position = KeyOverlayPosition(rawValue: raw)
            else { continue }
            item.title = position.title
        }
        for item in languageMenu.items {
            guard let raw = item.representedObject as? String,
                  let language = AppLanguage(rawValue: raw)
            else { continue }
            item.title = language.title
        }
    }

    private func build() {
        menu.autoenablesItems = false

        toggleItem.target = self
        toggleItem.action = #selector(toggleOverlay)

        opacityItem.title = "Opacity"
        opacityItem.view = opacitySlider
        opacitySlider.onChange = { [weak self] value in
            self?.app?.setOpacity(value / 100)
        }

        radiusItem.title = "Rounding"
        radiusItem.view = radiusSlider
        radiusSlider.onChange = { [weak self] value in
            self?.app?.setCornerRadius(value)
        }

        zoomItem.title = "Zoom"
        zoomItem.view = zoomSlider
        zoomSlider.onChange = { [weak self] value in
            self?.app?.setZoom(value / 100)
        }

        shapeItem.submenu = shapeMenu
        for shape in OverlayShape.allCases {
            let item = NSMenuItem(
                title: shape.title,
                action: #selector(selectShape(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = shape.rawValue
            shapeMenu.addItem(item)
        }

        sizeItem.view = sizeSlider
        sizeSlider.onChange = { [weak self] value in
            self?.app?.setCustomSize(value)
        }

        cameraItem.submenu = cameraMenu
        orientationItem.submenu = orientationMenu
        orientationMenu.autoenablesItems = false
        for orientation in OverlayOrientation.allCases {
            let item = NSMenuItem(
                title: orientation.title,
                action: #selector(selectOrientation(_:)),
                keyEquivalent: "")
            item.target = self
            item.representedObject = orientation.rawValue
            orientationMenu.addItem(item)
        }

        resolutionItem.submenu = resolutionMenu
        frameRateItem.submenu = frameRateMenu

        languageItem.submenu = languageMenu
        for language in AppLanguage.allCases {
            let item = NSMenuItem(
                title: language.title,
                action: #selector(selectLanguage(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = language.rawValue
            languageMenu.addItem(item)
        }

        borderItem.submenu = borderMenu
        for width in BorderWidth.allCases {
            let item = NSMenuItem(
                title: width.detail.isEmpty ? width.title : "\(width.title)  (\(width.detail))",
                action: #selector(selectBorderWidth(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = width.rawValue
            borderMenu.addItem(item)
        }
        borderMenu.addItem(.separator())
        colorItem.submenu = colorMenu
        borderMenu.addItem(colorItem)

        addColorItems(to: colorMenu, action: #selector(selectBorderColor(_:)))
        colorMenu.autoenablesItems = false

        cursorItem.submenu = cursorMenu
        cursorMenu.autoenablesItems = false
        cursorToggleItem.target = self
        cursorToggleItem.action = #selector(toggleCursorHighlight)
        cursorMenu.addItem(cursorToggleItem)
        cursorIdleItem.target = self
        cursorIdleItem.action = #selector(toggleCursorHideWhenIdle)
        cursorMenu.addItem(cursorIdleItem)
        cursorMenu.addItem(.separator())
        cursorSizeItem.view = cursorSizeSlider
        cursorSizeSlider.onChange = { [weak self] value in
            self?.app?.setCursorHighlightSize(value)
        }
        cursorMenu.addItem(cursorSizeItem)
        cursorOpacityItem.view = cursorOpacitySlider
        cursorOpacitySlider.onChange = { [weak self] value in
            self?.app?.setCursorHighlightOpacity(value / 100)
        }
        cursorMenu.addItem(cursorOpacityItem)
        cursorColorItem.submenu = cursorColorMenu
        cursorColorMenu.autoenablesItems = false
        cursorMenu.addItem(cursorColorItem)
        addColorItems(to: cursorColorMenu, action: #selector(selectCursorColor(_:)))

        keysItem.submenu = keysMenu
        keysMenu.autoenablesItems = false
        keysToggleItem.target = self
        keysToggleItem.action = #selector(toggleKeysOverlay)
        keysMenu.addItem(keysToggleItem)
        keysPermissionItem.target = self
        keysPermissionItem.action = #selector(openAccessibilitySettings)
        keysMenu.addItem(keysPermissionItem)
        keysMenu.addItem(.separator())
        keysSizeItem.view = keysSizeSlider
        keysSizeSlider.onChange = { [weak self] value in
            self?.app?.setKeysOverlaySize(value)
        }
        keysMenu.addItem(keysSizeItem)
        keysHistoryItem.view = keysHistorySlider
        keysHistorySlider.onChange = { [weak self] value in
            self?.app?.setKeysOverlayHistory(value)
        }
        keysMenu.addItem(keysHistoryItem)
        keysColorItem.submenu = keysColorMenu
        keysColorMenu.autoenablesItems = false
        keysMenu.addItem(keysColorItem)
        addColorItems(to: keysColorMenu, action: #selector(selectKeysColor(_:)))
        keysPositionItem.submenu = keysPositionMenu
        keysPositionMenu.autoenablesItems = false
        keysMenu.addItem(keysPositionItem)
        for position in KeyOverlayPosition.allCases {
            let item = NSMenuItem(
                title: position.title,
                action: #selector(selectKeysPosition(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = position.rawValue
            keysPositionMenu.addItem(item)
        }

        mirrorItem.target = self
        mirrorItem.action = #selector(toggleMirror)

        alwaysOnTopItem.target = self
        alwaysOnTopItem.action = #selector(toggleAlwaysOnTop)

        fullScreenItem.target = self
        fullScreenItem.action = #selector(toggleFullScreen)
        fullScreenItem.isEnabled = true

        resetItem.target = self
        resetItem.action = #selector(resetPosition)

        updateItem.target = self
        updateItem.action = #selector(checkForUpdates)

        aboutItem.target = self
        aboutItem.action = #selector(showAbout)

        quitItem.target = self
        quitItem.action = #selector(quit)
        quitItem.keyEquivalentModifierMask = .command

        advancedMenu.autoenablesItems = false
        advancedItem.submenu = advancedMenu
        advancedMenu.addItem(resolutionItem)
        advancedMenu.addItem(frameRateItem)
        advancedMenu.addItem(orientationItem)
        advancedMenu.addItem(.separator())
        advancedMenu.addItem(mirrorItem)
        advancedMenu.addItem(alwaysOnTopItem)
        advancedMenu.addItem(.separator())
        advancedMenu.addItem(resetItem)
        advancedMenu.addItem(updateItem)
        advancedMenu.addItem(languageItem)

        menu.addItem(cameraItem)
        menu.addItem(shapeItem)
        menu.addItem(borderItem)
        menu.addItem(.separator())
        menu.addItem(sizeItem)
        menu.addItem(opacityItem)
        menu.addItem(radiusItem)
        menu.addItem(zoomItem)
        menu.addItem(.separator())
        menu.addItem(cursorItem)
        menu.addItem(keysItem)
        menu.addItem(.separator())
        menu.addItem(advancedItem)
        menu.addItem(.separator())
        menu.addItem(fullScreenItem)
        menu.addItem(toggleItem)
        menu.addItem(.separator())
        menu.addItem(aboutItem)
        menu.addItem(quitItem)
    }

    /// Phones and their cameras in one flat list: each phone is a row and its
    /// cameras hang under it, indented. No extra submenu.
    private func addAndroidRows(to target: NSMenu, app: AppController) {
        let devices = app.androidDevices
        let settings = app.settings

        if case .noAdb = app.androidStatus {
            let item = NSMenuItem(
                title: L10n.s("adb is missing…", "Falta adb…"),
                action: #selector(showAndroidHelp),
                keyEquivalent: "")
            item.target = self
            target.addItem(item)
            return
        }

        guard !devices.isEmpty else {
            let item = NSMenuItem(
                title: L10n.s("Connect your Android by USB…", "Conecta tu Android por USB…"),
                action: #selector(showAndroidHelp),
                keyEquivalent: "")
            item.target = self
            target.addItem(item)
            return
        }

        let selected = settings.androidSerial
            ?? devices.first(where: { $0.isReady })?.serial

        for device in devices {
            let item = NSMenuItem(
                title: device.displayName,
                action: #selector(selectAndroidDevice(_:)),
                keyEquivalent: "")
            item.target = self
            item.representedObject = device.serial
            item.isEnabled = device.isReady
            item.state = (device.serial == selected && app.activeSource == .android) ? .on : .off
            target.addItem(item)

            guard device.serial == selected else { continue }

            if app.androidCameras.isEmpty {
                let loading = NSMenuItem(
                    title: L10n.s("Reading cameras…", "Leyendo cámaras…"),
                    action: nil,
                    keyEquivalent: "")
                loading.isEnabled = false
                loading.indentationLevel = 1
                target.addItem(loading)
                continue
            }
            for camera in app.androidCameras {
                let row = NSMenuItem(
                    title: camera.title,
                    action: #selector(selectAndroidCamera(_:)),
                    keyEquivalent: "")
                row.target = self
                row.tag = camera.id
                row.indentationLevel = 1
                row.state = (camera.id == settings.androidCameraID
                    && app.activeSource == .android) ? .on : .off
                target.addItem(row)
            }
        }
    }

    private func rebuildCameraMenu(devices: [CameraDeviceInfo], activeID: String?) {
        cameraMenu.removeAllItems()

        guard !devices.isEmpty else {
            let item = NSMenuItem(
                title: L10n.s("No Cameras Found", "No se encontraron cámaras"),
                action: nil,
                keyEquivalent: ""
            )
            item.isEnabled = false
            cameraMenu.addItem(item)
            if let app { addAndroidToCameraMenu(app) }
            return
        }

        for device in devices {
            let item = NSMenuItem(
                title: device.name,
                action: #selector(selectCamera(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = device.id
            item.state = (app?.activeSource == .camera && device.id == activeID) ? .on : .off
            cameraMenu.addItem(item)
        }
        if let app { addAndroidToCameraMenu(app) }
    }

    private func addAndroidToCameraMenu(_ app: AppController) {
        cameraMenu.addItem(.separator())
        addAndroidRows(to: cameraMenu, app: app)
    }

    private func rebuildResolutionMenu(_ app: AppController) {
        resolutionMenu.removeAllItems()
        resolutionMenu.autoenablesItems = false

        if app.activeSource == .android {
            for size in app.androidSizes(for: app.settings.androidCameraID) {
                let item = NSMenuItem(
                    title: "\(size.title)  (\(size.description))",
                    action: #selector(selectAndroidSize(_:)),
                    keyEquivalent: "")
                item.target = self
                item.representedObject = "\(size.width)x\(size.height)"
                item.state = (size.width == app.settings.androidWidth
                    && size.height == app.settings.androidHeight) ? .on : .off
                resolutionMenu.addItem(item)
            }
            return
        }

        let supported = app.supportedResolutions
        for resolution in CameraResolution.allCases {
            let item = NSMenuItem(
                title: "\(resolution.title)  (\(resolution.detail))",
                action: #selector(selectResolution(_:)),
                keyEquivalent: "")
            item.target = self
            item.representedObject = resolution.rawValue
            item.state = resolution == app.settings.resolution ? .on : .off
            item.isEnabled = supported.isEmpty || supported.contains(resolution)
            resolutionMenu.addItem(item)
        }
    }

    private func rebuildFrameRateMenu(_ app: AppController) {
        frameRateMenu.removeAllItems()
        frameRateMenu.autoenablesItems = false

        if app.activeSource == .android {
            let camera = app.androidCameras.first { $0.id == app.settings.androidCameraID }
                ?? app.androidCameras.first
            let rates = (camera?.frameRates ?? [30, 60]).filter { [15, 24, 30, 60].contains($0) }
            for rate in (rates.isEmpty ? [30, 60] : rates) {
                let item = NSMenuItem(
                    title: "\(rate) fps",
                    action: #selector(selectAndroidFrameRate(_:)),
                    keyEquivalent: "")
                item.target = self
                item.tag = rate
                item.state = rate == app.settings.androidFrameRate ? .on : .off
                frameRateMenu.addItem(item)
            }
            return
        }

        let enabled = app.activeCameraID != nil
        for frameRate in FrameRate.allCases {
            let item = NSMenuItem(
                title: "\(frameRate.title)  (\(frameRate.detail))",
                action: #selector(selectFrameRate(_:)),
                keyEquivalent: "")
            item.target = self
            item.tag = frameRate.rawValue
            item.state = frameRate == app.settings.frameRate ? .on : .off
            item.isEnabled = enabled
            frameRateMenu.addItem(item)
        }
    }

    private func addColorItems(to menu: NSMenu, action: Selector) {
        for color in BorderColor.allCases {
            let item = NSMenuItem(title: color.title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = color.rawValue
            item.image = swatch(color.color)
            menu.addItem(item)
        }
    }

    private func localizeColorMenu(_ menu: NSMenu) {
        for item in menu.items {
            guard let raw = item.representedObject as? String,
                  let color = BorderColor(rawValue: raw)
            else { continue }
            item.title = color.title
        }
    }

    private func refreshColorMenu(_ menu: NSMenu, selected: BorderColor) {
        for item in menu.items {
            guard let raw = item.representedObject as? String,
                  let color = BorderColor(rawValue: raw)
            else { continue }
            item.state = color == selected ? .on : .off
        }
    }

    private func swatch(_ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let path = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            color.setFill()
            path.fill()
            NSColor.separatorColor.setStroke()
            path.lineWidth = 1
            path.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }

    @objc private func toggleOverlay() {
        app?.toggleOverlay()
    }

    @objc private func selectShape(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let shape = OverlayShape(rawValue: raw)
        else { return }
        app?.setShape(shape)
    }

    @objc private func selectCamera(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        app?.selectCamera(id: id)
    }

    @objc private func selectResolution(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let resolution = CameraResolution(rawValue: raw)
        else { return }
        app?.setResolution(resolution)
    }

    @objc private func selectFrameRate(_ sender: NSMenuItem) {
        guard let frameRate = FrameRate(rawValue: sender.tag) else { return }
        app?.setFrameRate(frameRate)
    }

    @objc private func selectBorderWidth(_ sender: NSMenuItem) {
        guard let width = BorderWidth(rawValue: sender.tag) else { return }
        app?.setBorderWidth(width)
    }

    @objc private func selectBorderColor(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let color = BorderColor(rawValue: raw)
        else { return }
        app?.setBorderColor(color)
    }

    @objc private func toggleCursorHighlight() {
        app?.toggleCursorHighlight()
    }

    @objc private func toggleCursorHideWhenIdle() {
        app?.toggleCursorHideWhenIdle()
    }

    @objc private func selectCursorColor(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let color = BorderColor(rawValue: raw)
        else { return }
        app?.setCursorHighlightColor(color)
    }

    @objc private func toggleKeysOverlay() {
        app?.toggleKeysOverlay()
    }

    @objc private func openAccessibilitySettings() {
        app?.openAccessibilitySettings()
    }

    @objc private func selectKeysColor(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let color = BorderColor(rawValue: raw)
        else { return }
        app?.setKeysOverlayColor(color)
    }

    @objc private func selectKeysPosition(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let position = KeyOverlayPosition(rawValue: raw)
        else { return }
        app?.setKeysOverlayPosition(position)
    }

    @objc private func toggleFullScreen() {
        app?.toggleFullScreen()
    }

    @objc private func toggleMirror() {
        app?.toggleMirror()
    }

    @objc private func toggleAlwaysOnTop() {
        app?.toggleAlwaysOnTop()
    }

    @objc private func hideOverlayFromContext() {
        app?.hideOverlay()
    }

    @objc private func resetPosition() {
        app?.resetPosition()
    }

    @objc private func checkForUpdates() {
        app?.checkForUpdates()
    }

    @objc private func showAbout() {
        app?.showAbout()
    }

    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let language = AppLanguage(rawValue: raw)
        else { return }
        app?.setLanguage(language)
    }

    @objc private func showAndroidHelp() {
        app?.showAndroidHelp()
    }

    @objc private func selectAndroidDevice(_ sender: NSMenuItem) {
        guard let serial = sender.representedObject as? String else { return }
        app?.selectAndroidDevice(serial)
    }

    @objc private func selectAndroidCamera(_ sender: NSMenuItem) {
        app?.selectAndroidCamera(id: sender.tag)
    }

    @objc private func selectAndroidSize(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String else { return }
        let parts = raw.split(separator: "x").compactMap { Int($0) }
        guard parts.count == 2 else { return }
        app?.setAndroidSize(AndroidSize(width: parts[0], height: parts[1]))
    }

    @objc private func selectAndroidFrameRate(_ sender: NSMenuItem) {
        app?.setAndroidFrameRate(sender.tag)
    }

    @objc private func selectOrientation(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let orientation = OverlayOrientation(rawValue: raw)
        else { return }
        app?.setOrientation(orientation)
    }

    @objc private func quit() {
        app?.quit()
    }
}
