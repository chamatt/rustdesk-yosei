import AppKit
import Foundation
import CoreGraphics
import Network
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
    private let port: NWEndpoint.Port
    private let manager: VirtualDisplayManager
    private let queue = DispatchQueue(label: "dev.chamatt.yoseidesk.http")
    private var listener: NWListener?

    init(port: UInt16, manager: VirtualDisplayManager) {
        self.port = NWEndpoint.Port(rawValue: port)!
        self.manager = manager
    }

    func start() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let listener = try NWListener(using: params, on: port)
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                fputs("[yoseidesk-helper] listening on tcp *:\(self.port.rawValue)\n", stderr)
            case .failed(let err):
                fputs("[yoseidesk-helper] listener failed: \(err)\n", stderr)
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            self?.handle(conn)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        var buffer = Data()

        func receiveChunk() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
                guard let self = self else {
                    conn.cancel()
                    return
                }
                if let data = data, !data.isEmpty {
                    buffer.append(data)
                }
                if let (status, body) = self.tryProcessHTTP(buffer) {
                    self.sendResponse(conn: conn, status: status, body: body)
                    return
                }
                if isComplete || error != nil || buffer.count > 1_048_576 {
                    conn.cancel()
                    return
                }
                receiveChunk()
            }
        }
        receiveChunk()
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
        for line in lines.dropFirst() {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                contentLength = Int(val) ?? 0
            }
        }
        let bodyStart = headerEnd.upperBound
        let availableBody = data.count - bodyStart
        if availableBody < contentLength {
            return nil
        }
        let bodyData = data[bodyStart..<(bodyStart + contentLength)]

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        func encode(_ resp: DisplayResponse, status: String = "200 OK") -> (String, Data) {
            let json = (try? encoder.encode(resp)) ?? Data("{\"ok\":false}".utf8)
            return (status, json)
        }

        switch (method, path) {
        case ("GET", "/health"), ("GET", "/display"), ("GET", "/"):
            return encode(manager.snapshot(message: "ok", ok: true))

        case ("POST", "/display"):
            guard let req = try? JSONDecoder().decode(DisplayRequest.self, from: bodyData) else {
                return encode(manager.snapshot(message: "Invalid JSON body", ok: false), status: "400 Bad Request")
            }
            let resp = manager.configure(req)
            return encode(resp, status: resp.ok ? "200 OK" : "500 Internal Server Error")

        case ("POST", "/heartbeat"):
            struct HB: Codable { var ttlSeconds: Int? }
            let hb = try? JSONDecoder().decode(HB.self, from: bodyData)
            return encode(manager.heartbeat(ttl: hb?.ttlSeconds))

        case ("DELETE", "/display"):
            return encode(manager.destroy())

        default:
            return encode(manager.snapshot(message: "Not found", ok: false), status: "404 Not Found")
        }
    }

    private func sendResponse(conn: NWConnection, status: String, body: Data) {
        let header = "HTTP/1.1 \(status)\r\n" +
            "Content-Type: application/json\r\n" +
            "Content-Length: \(body.count)\r\n" +
            "Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        conn.send(content: payload, completion: .contentProcessed { _ in
            conn.cancel()
        })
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
