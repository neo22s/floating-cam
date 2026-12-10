// Floating Camera — MIT License. See LICENSE.

import Foundation

/// One phone seen by `adb devices -l`.
struct AndroidDevice: Equatable {
    let serial: String
    let model: String
    let state: String
    /// Filled from the phone: the commercial name reads better than a model code.
    var manufacturer = ""
    var marketName = ""

    var isReady: Bool { state == "device" }
    var isUnauthorized: Bool { state == "unauthorized" }

    var displayName: String {
        if !marketName.isEmpty { return marketName }
        if !manufacturer.isEmpty, !model.isEmpty { return "\(manufacturer) \(model)" }
        return model.isEmpty ? serial : model
    }
}

/// One camera declared by the phone (`list_cameras=true`).
struct AndroidCamera: Equatable {
    let id: Int
    let facing: String
    let maxWidth: Int
    let maxHeight: Int
    let frameRates: [Int]
    let zoom: ClosedRange<Double>?
    /// From the phone's camera metadata: focal length and its 35 mm equivalent.
    var focalMM: Double?
    var focal35mm: Int?

    /// "Back · 23 mm", "Back · 17 mm · ultra wide", "Front · 21 mm".
    var title: String {
        let direction = facing == "front"
            ? L10n.s("Front", "Frontal")
            : L10n.s("Back", "Trasera")
        guard let focal35mm else {
            return id == 0 || id == 1 ? direction : "\(direction) (\(id))"
        }
        var parts = [direction, "\(focal35mm) mm"]
        if focal35mm < 20 {
            parts.append(L10n.s("ultra wide", "ultra gran angular"))
        } else if focal35mm >= 60 {
            parts.append(L10n.s("tele", "tele"))
        }
        // Several sensors can share a focal length; the id tells them apart.
        if id > 1 {
            parts[parts.count - 1] += " (\(id))"
        }
        return parts.joined(separator: " · ")
    }
}

struct AndroidSize: Equatable, Hashable {
    let width: Int
    let height: Int

    var title: String {
        switch width {
        case 3840: return "4K"
        case 2560: return "1440p"
        case 1920: return "1080p"
        case 1280: return "720p"
        default: return "\(width)×\(height)"
        }
    }

    var description: String { "\(width) × \(height)" }
}

/// Parsers for the text `adb` and `scrcpy-server` print. Kept pure so they can be
/// tested without a phone.
enum AndroidOutput {
    static func parseDevices(_ text: String) -> [AndroidDevice] {
        var devices: [AndroidDevice] = []
        for line in text.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard parts.count >= 2 else { continue }
            let serial = String(parts[0])
            guard serial != "List" else { continue }          // "List of devices attached"
            let state = String(parts[1])
            var model = ""
            for part in parts.dropFirst(2) where part.hasPrefix("model:") {
                model = String(part.dropFirst("model:".count))
            }
            devices.append(AndroidDevice(serial: serial, model: model, state: state))
        }
        return devices
    }

    static func parseCameras(_ text: String) -> [AndroidCamera] {
        let pattern = #"--camera-id=(\d+)\s+\((back|front),\s*(\d+)x(\d+),\s*fps=\{([^}]*)\},\s*zoom-range=\[([\d.]+),\s*([\d.]+)\]\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        var cameras: [AndroidCamera] = []
        for line in text.split(separator: "\n") {
            let string = String(line)
            let range = NSRange(string.startIndex..<string.endIndex, in: string)
            guard let match = regex.firstMatch(in: string, range: range) else { continue }
            func group(_ index: Int) -> String {
                guard let range = Range(match.range(at: index), in: string) else { return "" }
                return String(string[range])
            }
            let rates = group(5)
                .split(separator: ",")
                .compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            let low = Double(group(6)) ?? 1
            let high = Double(group(7)) ?? 1
            cameras.append(AndroidCamera(
                id: Int(group(1)) ?? 0,
                facing: group(2),
                maxWidth: Int(group(3)) ?? 0,
                maxHeight: Int(group(4)) ?? 0,
                frameRates: rates,
                zoom: low...max(low, high)))
        }
        return cameras
    }

    /// Sizes grouped by camera id, from `list_camera_sizes=true`.
    static func parseCameraSizes(_ text: String) -> [Int: [AndroidSize]] {
        let cameraPattern = #"--camera-id=(\d+)"#
        let sizePattern = #"^\s*-\s*(\d+)x(\d+)\s*$"#
        let cameraRegex = try? NSRegularExpression(pattern: cameraPattern)
        let sizeRegex = try? NSRegularExpression(pattern: sizePattern)

        var result: [Int: [AndroidSize]] = [:]
        var current: Int?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let string = String(line)
            let range = NSRange(string.startIndex..<string.endIndex, in: string)

            if let cameraRegex, let match = cameraRegex.firstMatch(in: string, range: range),
               let idRange = Range(match.range(at: 1), in: string) {
                current = Int(string[idRange])
                continue
            }
            guard let current, current >= 0, let sizeRegex,
                  let match = sizeRegex.firstMatch(in: string, range: range),
                  let widthRange = Range(match.range(at: 1), in: string),
                  let heightRange = Range(match.range(at: 2), in: string),
                  let width = Int(string[widthRange]),
                  let height = Int(string[heightRange])
            else { continue }

            var sizes = result[current] ?? []
            let size = AndroidSize(width: width, height: height)
            if !sizes.contains(size) { sizes.append(size) }
            result[current] = sizes
        }
        return result
    }

    /// `cam 0 focal 6.62 eq 23` lines, from the phone's camera metadata.
    static func parseFocalLengths(_ text: String) -> [Int: (focal: Double, equivalent: Int)] {
        var result: [Int: (focal: Double, equivalent: Int)] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(whereSeparator: { $0 == " " })
            guard parts.count >= 6, parts[0] == "cam",
                  let id = Int(parts[1]),
                  let focal = Double(parts[3])
            else { continue }
            // The equivalent arrives as "23.00000000", not as an integer.
            let equivalent = Int(Double(parts[5]) ?? 0)
            result[id] = (focal, equivalent)
        }
        return result
    }

    /// `adb version` first line, or nil when the binary is too old to answer.
    static func parseVersion(_ text: String) -> String? {
        for line in text.split(separator: "\n") where line.contains("version") {
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if let last = parts.last { return String(last) }
        }
        return nil
    }
}
