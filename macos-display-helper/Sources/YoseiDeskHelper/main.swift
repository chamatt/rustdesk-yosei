import AppKit
import Foundation
import CoreGraphics
import Darwin
import CGVirtualDisplayBridge

struct DisplayRequest: Codable {
    var width: Int
    var height: Int
    var hiDPI: Bool?
    var refreshRate: Double?
    var mode: String? // "beside" | "only"
    var ttlSeconds: Int?
}

struct DisplayInfo: Codable {
    var id: UInt32
    var index: Int
    var x: Int
    var y: Int
    var width: Int
    var height: Int
    var pixelWidth: Int
    var pixelHeight: Int
    var isMain: Bool
    var isVirtual: Bool
}

struct DisplayResponse: Codable {
    var ok: Bool
    var message: String?
    var active: Bool
    var displayId: UInt32?
    var displayIndex: Int?
    var width: Int?
    var height: Int?
    var pixelWidth: Int?
    var pixelHeight: Int?
    var mode: String?
    var hostname: String
    var displays: [DisplayInfo]
}

final class VirtualDisplayManager {
    private var virtualDisplay: CGVirtualDisplay?
    private var currentWidth: Int = 0
    private var currentHeight: Int = 0
    private var currentHiDPI: Bool = true
    private var currentMode: String = "beside"
    private var savedMainDisplayID: CGDirectDisplayID?
    private var lastHeartbeat: Date = .distantPast
    private var ttlSeconds: TimeInterval = 60
    private var watchdogTimer: DispatchSourceTimer?
    private var serialCounter: UInt32 = (UInt32(Date().timeIntervalSince1970) & 0xFFFF) | 0x100

    init() {
        startWatchdog()
    }

    private func onMain<T>(_ block: () -> T) -> T {
        if Thread.isMainThread {
            return autoreleasepool(invoking: block)
        }
        return DispatchQueue.main.sync {
            autoreleasepool(invoking: block)
        }
    }

    private func pumpMainRunLoop(_ duration: TimeInterval) {
        let deadline = Date().addingTimeInterval(duration)
        while Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
    }

    private func startWatchdog() {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 10, repeating: 10)
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            if self.virtualDisplay != nil && Date().timeIntervalSince(self.lastHeartbeat) > self.ttlSeconds {
                fputs("[yoseidesk-helper] heartbeat expired, removing virtual display\n", stderr)
                self.destroyLocked()
            }
        }
        timer.resume()
        watchdogTimer = timer
    }

    func snapshot(message: String? = nil, ok: Bool = true) -> DisplayResponse {
        onMain {
            pumpMainRunLoop(0.02)
            return snapshotLocked(message: message, ok: ok)
        }
    }

    func heartbeat(ttl: Int?) -> DisplayResponse {
        onMain {
            if let ttl = ttl, ttl >= 15, ttl <= 600 {
                ttlSeconds = TimeInterval(ttl)
            }
            lastHeartbeat = Date()
            return snapshotLocked(message: "heartbeat ok", ok: true)
        }
    }

    func configure(_ req: DisplayRequest) -> DisplayResponse {
        onMain {
            return autoreleasepool {
                let hiDPI = req.hiDPI ?? true
                let maxLogical = hiDPI ? 1920 : 3840
                let width = max(320, min(maxLogical, (req.width / 2) * 2))
                let height = max(320, min(maxLogical, (req.height / 2) * 2))
                let refresh = max(30.0, min(120.0, req.refreshRate ?? 60.0))
                let mode = (req.mode == "only") ? "only" : "beside"
                if let ttl = req.ttlSeconds, ttl >= 15, ttl <= 600 {
                    ttlSeconds = TimeInterval(ttl)
                }
                lastHeartbeat = Date()

                let settings = CGVirtualDisplaySettings()
                settings.hiDPI = hiDPI ? 1 : 0
                var modes: [CGVirtualDisplayMode] = [
                    CGVirtualDisplayMode(
                        width: UInt(width),
                        height: UInt(height),
                        refreshRate: CGFloat(refresh)
                    )
                ]
                if hiDPI {
                    modes.append(
                        CGVirtualDisplayMode(
                            width: UInt(width * 2),
                            height: UInt(height * 2),
                            refreshRate: CGFloat(refresh)
                        )
                    )
                }
                settings.modes = modes

                let needsModeUpdate = virtualDisplay == nil
                    || currentWidth != width
                    || currentHeight != height
                    || currentHiDPI != hiDPI

                if needsModeUpdate {
                    if savedMainDisplayID == nil {
                        savedMainDisplayID = CGMainDisplayID()
                    }

                    var appliedInPlace = false
                    if let existing = virtualDisplay {
                        if existing.apply(settings) {
                            appliedInPlace = true
                        } else {
                            fputs("[yoseidesk-helper] in-place applySettings failed, recreating virtual display\n", stderr)
                            restoreMainDisplayIfNeededLocked()
                            autoreleasepool {
                                virtualDisplay = nil
                            }
                            pumpMainRunLoop(0.5)
                        }
                    }

                    if !appliedInPlace {
                        let descriptor = CGVirtualDisplayDescriptor()
                        descriptor.queue = DispatchQueue(label: "dev.chamatt.yoseidesk.cgvd")
                        descriptor.name = "YoseiDesk Display"
                        // Allocate with 3840x3840 ceiling so portrait <-> landscape and density
                        // changes can apply in-place without tearing down the display.
                        descriptor.maxPixelsWide = 3840
                        descriptor.maxPixelsHigh = 3840
                        let mmPerPt = 25.4 / 150.0
                        descriptor.sizeInMillimeters = CGSize(
                            width: Double(width) * mmPerPt,
                            height: Double(height) * mmPerPt
                        )
                        serialCounter &+= 1
                        descriptor.serialNum = serialCounter
                        descriptor.productID = 0x1701
                        descriptor.vendorID = 0x5944
                        descriptor.redPrimary = CGPoint(x: 0.680, y: 0.320)
                        descriptor.greenPrimary = CGPoint(x: 0.265, y: 0.690)
                        descriptor.bluePrimary = CGPoint(x: 0.150, y: 0.060)
                        descriptor.whitePoint = CGPoint(x: 0.3127, y: 0.3290)
                        descriptor.terminationHandler = { _, _ in
                            fputs("[yoseidesk-helper] virtual display terminated by system\n", stderr)
                        }

                        guard let display = CGVirtualDisplay(descriptor: descriptor) else {
                            return snapshotLocked(message: "Failed to allocate CGVirtualDisplay", ok: false)
                        }

                        guard display.apply(settings) else {
                            return snapshotLocked(message: "Failed to apply CGVirtualDisplaySettings", ok: false)
                        }

                        virtualDisplay = display
                    }

                    currentWidth = width
                    currentHeight = height
                    currentHiDPI = hiDPI

                    if let vID = virtualDisplay?.displayID {
                        waitForDisplayOnlineLocked(displayID: vID, timeout: 1.5)
                        selectBestModeLocked(displayID: vID, targetWidth: width, targetHeight: height, hiDPI: hiDPI)
                        pumpMainRunLoop(0.15)
                    }
                }

                currentMode = mode
                applyDisplayArrangementLocked(mode: mode)
                pumpMainRunLoop(0.2)

                return snapshotLocked(message: "virtual display active (\(width)x\(height) \(hiDPI ? "HiDPI" : "1x") \(mode))", ok: true)
            }
        }
    }

    private func waitForDisplayOnlineLocked(displayID: CGDirectDisplayID, timeout: TimeInterval) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            pumpMainRunLoop(0.05)
            let online = listDisplayIDsLocked()
            if online.contains(displayID) {
                return
            }
        }
    }

    private func selectBestModeLocked(displayID: CGDirectDisplayID, targetWidth: Int, targetHeight: Int, hiDPI: Bool) {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode] else {
            return
        }
        let desiredPixelW = hiDPI ? targetWidth * 2 : targetWidth
        let desiredPixelH = hiDPI ? targetHeight * 2 : targetHeight

        let exactHiDPI = modes.first {
            $0.width == targetWidth && $0.height == targetHeight &&
            $0.pixelWidth == desiredPixelW && $0.pixelHeight == desiredPixelH
        }
        let exactLogical = modes.first {
            $0.width == targetWidth && $0.height == targetHeight
        }
        if let chosen = exactHiDPI ?? exactLogical {
            CGDisplaySetDisplayMode(displayID, chosen, nil)
        }
    }

    func destroy() -> DisplayResponse {
        onMain {
            destroyLocked()
            return snapshotLocked(message: "virtual display removed", ok: true)
        }
    }

    private func destroyLocked() {
        autoreleasepool {
            restoreMainDisplayIfNeededLocked()
            virtualDisplay = nil
        }
        currentWidth = 0
        currentHeight = 0
        currentMode = "beside"
        savedMainDisplayID = nil
        pumpMainRunLoop(0.45)
    }

    private func applyDisplayArrangementLocked(mode: String) {
        guard let vDisp = virtualDisplay else { return }
        let vID = vDisp.displayID
        let origMain = savedMainDisplayID ?? CGMainDisplayID()

        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success, let config = configRef else {
            return
        }

        if mode == "only" && origMain != vID {
            let vBounds = CGDisplayBounds(vID)
            CGConfigureDisplayOrigin(config, vID, 0, 0)
            CGConfigureDisplayOrigin(config, origMain, Int32(vBounds.width), Int32(vBounds.height))
        } else if origMain != vID {
            let mainBounds = CGDisplayBounds(origMain)
            CGConfigureDisplayOrigin(config, origMain, 0, 0)
            CGConfigureDisplayOrigin(config, vID, Int32(mainBounds.width), 0)
        }

        CGCompleteDisplayConfiguration(config, .forSession)
    }

    private func restoreMainDisplayIfNeededLocked() {
        guard let origMain = savedMainDisplayID, origMain != CGMainDisplayID() else { return }
        let online = listDisplayIDsLocked()
        guard online.contains(origMain) else { return }
        var configRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configRef) == .success, let config = configRef else {
            return
        }
        CGConfigureDisplayOrigin(config, origMain, 0, 0)
        CGCompleteDisplayConfiguration(config, .forSession)
    }

    private func listDisplayIDsLocked() -> [CGDirectDisplayID] {
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &displayCount)
        guard displayCount > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        CGGetOnlineDisplayList(displayCount, &ids, &displayCount)
        return Array(ids.prefix(Int(displayCount)))
    }

    private func listDisplaysLocked() -> [DisplayInfo] {
        let ids = listDisplayIDsLocked()
        let vID = virtualDisplay?.displayID
        let mainID = CGMainDisplayID()

        return ids.enumerated().map { idx, id in
            let bounds = CGDisplayBounds(id)
            let mode = CGDisplayCopyDisplayMode(id)
            let pxW = mode?.pixelWidth ?? Int(bounds.width)
            let pxH = mode?.pixelHeight ?? Int(bounds.height)
            return DisplayInfo(
                id: id,
                index: idx,
                x: Int(bounds.origin.x),
                y: Int(bounds.origin.y),
                width: Int(bounds.width),
                height: Int(bounds.height),
                pixelWidth: pxW,
                pixelHeight: pxH,
                isMain: id == mainID,
                isVirtual: (vID != nil && id == vID)
            )
        }
    }

    private func snapshotLocked(message: String?, ok: Bool) -> DisplayResponse {
        let displays = listDisplaysLocked()
        let vInfo = displays.first(where: { $0.isVirtual })
        return DisplayResponse(
            ok: ok,
            message: message,
            active: virtualDisplay != nil,
            displayId: vInfo?.id,
            displayIndex: vInfo?.index,
            width: vInfo?.width,
            height: vInfo?.height,
            pixelWidth: vInfo?.pixelWidth,
            pixelHeight: vInfo?.pixelHeight,
            mode: virtualDisplay != nil ? currentMode : nil,
            hostname: Host.current().localizedName ?? ProcessInfo.processInfo.hostName,
            displays: displays
        )
    }
}

final class HTTPServer {
    private let port: UInt16
    private let manager: VirtualDisplayManager
    private let acceptQueue = DispatchQueue(label: "dev.chamatt.yoseidesk.accept")
    private let clientQueue = DispatchQueue(label: "dev.chamatt.yoseidesk.http", attributes: .concurrent)
    private var listenFD: Int32 = -1

    init(port: UInt16, manager: VirtualDisplayManager) {
        self.port = port
        self.manager = manager
    }

    func start() throws {
        // Use a standard dual-stack POSIX TCP socket (AF_INET6 with IPV6_V6ONLY=0)
        // so connections succeed uniformly over loopback, LAN, and Tailscale utun interfaces.
        let fd = Darwin.socket(AF_INET6, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var v6only: Int32 = 0
        setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &v6only, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in6()
        addr.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        addr.sin6_family = sa_family_t(AF_INET6)
        addr.sin6_port = port.bigEndian
        addr.sin6_addr = in6addr_any

        let bindRes = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(fd, sa, socklen_t(MemoryLayout<sockaddr_in6>.size))
            }
        }
        guard bindRes == 0 else {
            let err = Int(errno)
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: err)
        }
        guard Darwin.listen(fd, 32) == 0 else {
            let err = Int(errno)
            Darwin.close(fd)
            throw NSError(domain: NSPOSIXErrorDomain, code: err)
        }

        listenFD = fd
        fputs("[yoseidesk-helper] listening on tcp *:\(port)\n", stderr)

        acceptQueue.async { [weak self] in
            self?.acceptLoop()
        }
    }

    private func acceptLoop() {
        while listenFD >= 0 {
            var clientAddr = sockaddr_storage()
            var clientLen = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    Darwin.accept(listenFD, sa, &clientLen)
                }
            }
            if clientFD < 0 {
                if errno == EINTR { continue }
                if listenFD < 0 { break }
                usleep(50_000)
                continue
            }
            var nosigpipe: Int32 = 1
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &nosigpipe, socklen_t(MemoryLayout<Int32>.size))
            var tv = timeval(tv_sec: 5, tv_usec: 0)
            setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

            clientQueue.async { [weak self] in
                self?.handleClient(fd: clientFD)
            }
        }
    }

    private func handleClient(fd: Int32) {
        defer { Darwin.close(fd) }
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 16384)

        while buffer.count < 1_048_576 {
            let n = Darwin.recv(fd, &chunk, chunk.count, 0)
            if n <= 0 { break }
            buffer.append(contentsOf: chunk[0..<n])
            if let (status, body) = tryProcessHTTP(buffer) {
                sendResponse(fd: fd, status: status, body: body)
                return
            }
        }
    }

    private func tryProcessHTTP(_ data: Data) -> (String, Data)? {
        guard let separator = "\r\n\r\n".data(using: .utf8),
              let headerEnd = data.range(of: separator) else {
            return nil
        }
        let headerData = data[..<headerEnd.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return ("400 Bad Request", Data("{\"ok\":false}".utf8))
        }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            return ("400 Bad Request", Data("{\"ok\":false}".utf8))
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            return ("400 Bad Request", Data("{\"ok\":false}".utf8))
        }
        let method = String(parts[0]).uppercased()
        let rawPath = String(parts[1])
        let path = rawPath.split(separator: "?").first.map(String.init) ?? rawPath

        var contentLength = 0
        var isChunked = false
        for line in lines.dropFirst() {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                contentLength = Int(val) ?? 0
            } else if lower.hasPrefix("transfer-encoding:") && lower.contains("chunked") {
                isChunked = true
            }
        }
        let bodyStart = headerEnd.upperBound
        let bodyData: Data
        if isChunked {
            guard let decoded = decodeChunkedBody(Data(data[bodyStart...])) else {
                return nil
            }
            bodyData = decoded
        } else {
            let availableBody = data.count - bodyStart
            if availableBody < contentLength {
                return nil
            }
            bodyData = Data(data[bodyStart..<(bodyStart + contentLength)])
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        func encode(_ resp: DisplayResponse, status: String = "200 OK") -> (String, Data) {
            let json = (try? encoder.encode(resp)) ?? Data("{\"ok\":false}".utf8)
            return (status, json)
        }

        let result: (String, Data)
        switch (method, path) {
        case ("GET", "/health"), ("GET", "/display"), ("GET", "/"):
            result = encode(manager.snapshot(message: "ok", ok: true))

        case ("POST", "/display"):
            if let req = try? JSONDecoder().decode(DisplayRequest.self, from: bodyData) {
                let resp = manager.configure(req)
                result = encode(resp, status: resp.ok ? "200 OK" : "500 Internal Server Error")
            } else {
                result = encode(manager.snapshot(message: "Invalid JSON body", ok: false), status: "400 Bad Request")
            }

        case ("POST", "/heartbeat"):
            struct HB: Codable { var ttlSeconds: Int? }
            let hb = try? JSONDecoder().decode(HB.self, from: bodyData)
            result = encode(manager.heartbeat(ttl: hb?.ttlSeconds))

        case ("DELETE", "/display"):
            result = encode(manager.destroy())

        default:
            result = encode(manager.snapshot(message: "Not found", ok: false), status: "404 Not Found")
        }
        if path != "/health" && path != "/heartbeat" {
            fputs("[yoseidesk-helper] \(method) \(path) (body=\(bodyData.count)B chunked=\(isChunked)) -> \(result.0)\n", stderr)
        }
        return result
    }

    private func decodeChunkedBody(_ raw: Data) -> Data? {
        var out = Data()
        var idx = raw.startIndex
        let crlf = Data([0x0D, 0x0A])
        while true {
            guard let lineEnd = raw.range(of: crlf, in: idx..<raw.endIndex) else {
                return nil
            }
            let sizeStr = String(data: raw[idx..<lineEnd.lowerBound], encoding: .utf8)?
                .split(separator: ";").first?
                .trimmingCharacters(in: .whitespaces) ?? ""
            guard let chunkSize = Int(sizeStr, radix: 16) else {
                return Data()
            }
            idx = lineEnd.upperBound
            if chunkSize == 0 {
                // Need trailing CRLF (or trailer + CRLF)
                if raw.range(of: crlf, in: idx..<raw.endIndex) != nil || idx == raw.endIndex {
                    return out
                }
                return nil
            }
            if raw.distance(from: idx, to: raw.endIndex) < chunkSize + 2 {
                return nil
            }
            out.append(raw[idx..<raw.index(idx, offsetBy: chunkSize)])
            idx = raw.index(idx, offsetBy: chunkSize + 2)
        }
    }

    private func sendResponse(fd: Int32, status: String, body: Data) {
        let header = "HTTP/1.1 \(status)\r\n" +
            "Content-Type: application/json\r\n" +
            "Content-Length: \(body.count)\r\n" +
            "Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        payload.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var sent = 0
            while sent < payload.count {
                let n = Darwin.send(fd, base.advanced(by: sent), payload.count - sent, 0)
                if n <= 0 { break }
                sent += n
            }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
app.finishLaunching()

let portArg: UInt16 = {
    if let idx = CommandLine.arguments.firstIndex(of: "--port"),
       idx + 1 < CommandLine.arguments.count,
       let p = UInt16(CommandLine.arguments[idx + 1]) {
        return p
    }
    return 7719
}()

let manager = VirtualDisplayManager()
let server = HTTPServer(port: portArg, manager: manager)

signal(SIGINT, SIG_IGN)
signal(SIGTERM, SIG_IGN)
let sigInt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
let sigTerm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
let shutdown: () -> Void = {
    fputs("[yoseidesk-helper] shutting down and cleaning up virtual display\n", stderr)
    _ = manager.destroy()
    exit(0)
}
sigInt.setEventHandler(handler: shutdown)
sigTerm.setEventHandler(handler: shutdown)
sigInt.resume()
sigTerm.resume()

do {
    try server.start()
} catch {
    fputs("[yoseidesk-helper] failed to start server: \(error)\n", stderr)
    exit(1)
}

app.run()
