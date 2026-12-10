// Floating Camera — MIT License. See LICENSE.

import AppKit

/// Everything the user needs to know when the phone cannot be used, plus the
/// one command that fixes the common case.
enum AndroidInstructions {
    enum Kind {
        case adb
        case device
        case unauthorized
    }

    static let installCommand = "brew install --cask android-platform-tools"

    static let developOptionsHint = L10n.s(
        "Settings → About phone → tap Build number seven times → Developer options → USB debugging",
        "Ajustes → Información del teléfono → toca Número de compilación 7 veces → Opciones de desarrollador → Depuración USB")

    static func message(for error: AndroidError) -> String {
        switch error {
        case .noAdb:
            return L10n.s(
                "adb is missing. It is the tool that talks to your Android.",
                "Falta adb, la herramienta que habla con tu Android.")
        case .noDevice:
            return L10n.s(
                "Connect your Android by USB.",
                "Conecta tu Android por USB.")
        case .unauthorized:
            return L10n.s(
                "Accept the “Allow USB debugging?” dialog on the phone.",
                "Acepta el diálogo «¿Permitir depuración USB?» en el teléfono.")
        case .noServer:
            return L10n.s(
                "The bundled scrcpy server is missing.",
                "Falta el servidor de scrcpy incluido en la app.")
        case .forwardFailed, .connectFailed:
            return error.errorDescription ?? ""
        }
    }

    static func present(_ kind: Kind, onRetry: @escaping () -> Void) {
        let alert = NSAlert()
        alert.alertStyle = .informational

        switch kind {
        case .adb:
            alert.messageText = L10n.s("adb is missing", "Falta adb")
            alert.informativeText = L10n.s(
                "Floating Camera needs adb to talk to your Android. Install it with Homebrew, then press Check again.",
                "Floating Camera necesita adb para hablar con tu Android. Instálalo con Homebrew y pulsa Comprobar otra vez.")
            alert.accessoryView = commandView()
        case .device:
            alert.messageText = L10n.s("Connect your Android", "Conecta tu Android")
            alert.informativeText = L10n.s(
                """
                1. Enable developer options: \(developOptionsHint)
                2. Plug the phone in and choose “File transfers”.
                3. Accept the “Allow USB debugging?” dialog on the phone.
                4. Keep the screen unlocked while it connects.
                """,
                """
                1. Activa las opciones de desarrollo: \(developOptionsHint)
                2. Conecta el móvil y elige «Transferencia de archivos».
                3. Acepta el diálogo «¿Permitir depuración USB?» en el teléfono.
                4. Mantén la pantalla desbloqueada mientras conecta.
                """)
        case .unauthorized:
            alert.messageText = L10n.s("Waiting for permission", "Falta el permiso")
            alert.informativeText = L10n.s(
                "Unlock the phone and accept the “Allow USB debugging?” dialog. If it does not appear, unplug and plug the cable again.",
                "Desbloquea el teléfono y acepta el diálogo «¿Permitir depuración USB?». Si no aparece, desenchufa y vuelve a enchufar el cable.")
        }

        alert.addButton(withTitle: L10n.s("Copy command", "Copiar comando"))
        alert.addButton(withTitle: L10n.s("Open Terminal", "Abrir Terminal"))
        alert.addButton(withTitle: L10n.s("Check again", "Comprobar otra vez"))
        alert.addButton(withTitle: L10n.s("Close", "Cerrar"))

        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(installCommand, forType: .string)
        case .alertSecondButtonReturn:
            openTerminal()
        case .alertThirdButtonReturn:
            onRetry()
        default:
            break
        }
    }

    private static func commandView() -> NSView {
        let field = NSTextField(labelWithString: installCommand)
        field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        field.isSelectable = true
        field.lineBreakMode = .byTruncatingMiddle
        field.frame = NSRect(x: 0, y: 0, width: 420, height: 20)

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 20))
        container.addSubview(field)
        return container
    }

    static func openTerminal() {
        let candidates = [
            "/System/Applications/Utilities/Terminal.app",
            "/Applications/Utilities/Terminal.app",
        ]
        guard let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) })
        else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }
}
