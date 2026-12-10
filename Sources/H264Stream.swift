// Floating Camera — MIT License. See LICENSE.

import AVFoundation
import CoreMedia
import Foundation

/// Turns the H.264 packets scrcpy sends into sample buffers VideoToolbox can
/// decode. Pure data handling, so it can be exercised with fixtures.
final class H264PacketDecoder {
    private(set) var format: CMFormatDescription?
    private(set) var width = 0
    private(set) var height = 0
    private var sps: [UInt8]?
    private var pps: [UInt8]?

    func consumeConfig(_ payload: [UInt8]) -> Bool {
        for unit in Self.splitNALUnits(payload) {
            guard let header = unit.first else { continue }
            switch header & 0x1F {
            case 7: sps = unit
            case 8: pps = unit
            default: break
            }
        }
        guard let sps, let pps, format == nil else { return format != nil }

        var description: CMFormatDescription?
        let status = sps.withUnsafeBufferPointer { spsBuffer in
            pps.withUnsafeBufferPointer { ppsBuffer in
                let pointers: [UnsafePointer<UInt8>] = [
                    spsBuffer.baseAddress!, ppsBuffer.baseAddress!,
                ]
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
        guard status == noErr, let description else { return false }
        format = description
        let dimensions = CMVideoFormatDescriptionGetDimensions(description)
        width = Int(dimensions.width)
        height = Int(dimensions.height)
        return true
    }

    func makeSampleBuffer(_ payload: [UInt8], isKey: Bool, presentationTime: CMTime) -> CMSampleBuffer? {
        guard let format else { return nil }
        let units = Self.splitNALUnits(payload)
        guard !units.isEmpty else { return nil }

        // Annex-B → AVCC: VideoToolbox wants 4-byte big-endian lengths instead
        // of start codes.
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
            duration: CMTime(value: 1, timescale: 60),
            presentationTimeStamp: presentationTime,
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

        // There are no timestamps in this stream: show every frame on arrival.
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

    static func splitNALUnits(_ bytes: [UInt8]) -> [[UInt8]] {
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
}

/// Reads scrcpy's framed video protocol off a TCP socket and hands decoded
/// sample buffers to a display layer.
final class H264Stream {
    private let fd: Int32
    private let queue: DispatchQueue
    private var running = true

    var onDimensions: ((Int, Int) -> Void)?
    var onSample: ((CMSampleBuffer) -> Void)?
    var onEnd: (() -> Void)?

    init(port: Int, queue: DispatchQueue) throws {
        guard let fd = Self.connect(port: port) else {
            throw AndroidError.connectFailed(port)
        }
        self.fd = fd
        self.queue = queue
    }

    func start() {
        queue.async { [self] in
            readLoop()
        }
    }

    func stop() {
        running = false
        shutdown(fd, SHUT_RDWR)
        close(fd)
    }

    private func readLoop() {
        defer {
            close(fd)
            running = false
            onEnd?()
        }

        // First socket: 1 dummy byte, a 64-byte device name, then the codec id.
        let h264: [UInt8] = [0x68, 0x32, 0x36, 0x34]
        var window: [UInt8] = []
        while running, window.count < 200 {
            guard let byte = readExact(1) else { return }
            window.append(byte[0])
            if window.count >= 4, Array(window.suffix(4)) == h264 { break }
        }
        guard Array(window.suffix(4)) == h264 else { return }

        let decoder = H264PacketDecoder()
        while running {
            guard let header = readExact(12) else { return }
            let flags = Self.readUInt64(header, 0)
            let size = Int(Self.readUInt32(header, 8))

            // Session packet: carries the frame size after a rotation.
            if flags & 0x8000_0000_0000_0000 != 0 {
                onDimensions?(Int(Self.readUInt32(header, 4)), Int(Self.readUInt32(header, 8)))
                continue
            }

            guard size > 0, size < 64 * 1024 * 1024, let payload = readExact(size) else { return }

            let isConfig = flags & 0x4000_0000_0000_0000 != 0
            let isKey = flags & 0x2000_0000_0000_0000 != 0

            if isConfig {
                if decoder.consumeConfig(payload) {
                    onDimensions?(decoder.width, decoder.height)
                }
                continue
            }
            // Some devices only send the parameter sets inline with the first frame.
            if decoder.format == nil, !decoder.consumeConfig(payload) { continue }
            guard let sample = decoder.makeSampleBuffer(
                payload,
                isKey: isKey,
                presentationTime: CMClockGetTime(CMClockGetHostTimeClock())
            ) else { continue }
            onSample?(sample)
        }
    }

    private func readExact(_ count: Int) -> [UInt8]? {
        var buffer = [UInt8](repeating: 0, count: count)
        var offset = 0
        while offset < count {
            let read = buffer.withUnsafeMutableBytes { raw in
                Darwin.read(fd, raw.baseAddress!.advanced(by: offset), count - offset)
            }
            if read <= 0 { return nil }
            offset += read
        }
        return buffer
    }

    private static func connect(port: Int) -> Int32? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(UInt16(port).bigEndian)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { raw in
                Darwin.connect(fd, raw, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else {
            close(fd)
            return nil
        }
        return fd
    }

    private static func readUInt32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24) | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8) | UInt32(bytes[offset + 3])
    }

    private static func readUInt64(_ bytes: [UInt8], _ offset: Int) -> UInt64 {
        var value: UInt64 = 0
        for index in 0..<8 { value = (value << 8) | UInt64(bytes[offset + index]) }
        return value
    }
}
