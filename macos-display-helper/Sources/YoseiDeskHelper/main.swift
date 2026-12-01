import AppKit
import ApplicationServices
import Foundation
import CoreGraphics
import Darwin
import CGVirtualDisplayBridge

private final class CoreDockBridge {
    private typealias GetAutoHideFn = @convention(c) () -> Bool
    private typealias SetAutoHideFn = @convention(c) (Bool) -> Void

    private static let handle = dlopen(
        "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices",
        RTLD_LAZY
    )
    private static let getFn: GetAutoHideFn? = {
        guard let h = handle, let s = dlsym(h, "CoreDockGetAutoHideEnabled") else { return nil }
        return unsafeBitCast(s, to: GetAutoHideFn.self)
    }()
    private static let setFn: SetAutoHideFn? = {
        guard let h = handle, let s = dlsym(h, "CoreDockSetAutoHideEnabled") else { return nil }
        return unsafeBitCast(s, to: SetAutoHideFn.self)
    }()

    static var isAutoHideEnabled: Bool {
        getFn?() ?? false
    }

    static func setAutoHideEnabled(_ enabled: Bool) {
        setFn?(enabled)
    }
}

struct DisplayRequest: Codable {
    var width: Int
    var height: Int
    var hiDPI: Bool?
    var refreshRate: Double?
    var mode: String? // "beside" | "only"
    var ttlSeconds: Int?
    var hideDock: Bool?
    var autoFillWindows: Bool?
}

struct MacAppItem: Codable {
    var name: String
    var bundleId: String
    var running: Bool
    var active: Bool
    var iconBase64: String?
}

struct AppsResponse: Codable {
    var ok: Bool
    var apps: [MacAppItem]
    var accessibilityGranted: Bool
    var dockHidden: Bool
    var autoFillWindows: Bool
}

struct ActivateAppRequest: Codable {
    var bundleId: String
    var fillScreen: Bool?
}

struct FocusResponse: Codable {
    var ok: Bool
    var accessibilityGranted: Bool
    var isTextInput: Bool
    var role: String
    var subrole: String
    var appBundleId: String
    var elementId: String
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
    var accessibilityGranted: Bool?
    var dockHidden: Bool?
    var autoFillWindows: Bool?
}

final class VirtualDisplayManager {
    private var virtualDisplay: CGVirtualDisplay?
    private var currentWidth: Int = 0
    private var currentHeight: Int = 0
    private var currentHiDPI: Bool = true
    private var baseWidth: Int = 0
    private var baseHeight: Int = 0
    private var baseHiDPI: Bool = true
    private var baseRefresh: Double = 60.0
    private var isAdjustingForWindow: Bool = false
    private var pendingWindowFitWorkItem: DispatchWorkItem?
    private var currentMode: String = "beside"
    private var savedMainDisplayID: CGDirectDisplayID?
    private var savedDockAutoHide: Bool?
    private var hideDockRequested: Bool = true
    private var autoFillWindowsEnabled: Bool = true
    private var iconCache: [String: String] = [:]
    private var axEnabledPids: Set<pid_t> = []
    private var workspaceObserver: NSObjectProtocol?
    private var lastHeartbeat: Date = .distantPast
    private var ttlSeconds: TimeInterval = 300
    private var watchdogTimer: DispatchSourceTimer?
    private let fixedSerialNumber: UInt32 = 0x59440001

    init() {
        startWatchdog()
        startWorkspaceObserver()
    }

    private func startWorkspaceObserver() {
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notif in
            guard let self = self,
                  self.virtualDisplay != nil,
                  self.autoFillWindowsEnabled,
                  AXIsProcessTrusted() else {
                return
            }
            let app = notif.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                guard let self = self, self.virtualDisplay != nil, self.autoFillWindowsEnabled else { return }
                self.fitAppWindowToVirtualDisplayLocked(pid: app?.processIdentifier)
            }
        }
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
            if let ttl = ttl, ttl >= 15, ttl <= 1800 {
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
                var reqW = Double(max(320, req.width))
                var reqH = Double(max(320, req.height))
                if hiDPI {
                    // macOS WindowServer requires min(logicalWidth, logicalHeight) >= 600
                    // for isUsableForDesktopGUI() HiDPI @2x modes; smaller returns
                    // kCGErrorIllegalArgument (1001) and falls back to blurry 1x.
                    let minSide = min(reqW, reqH)
                    if minSide < 600.0 {
                        let k = 600.0 / minSide
                        reqW *= k
                        reqH *= k
                    }
                    let maxSide = max(reqW, reqH)
                    if maxSide > Double(maxLogical) {
                        let k = Double(maxLogical) / maxSide
                        reqW *= k
                        reqH *= k
                    }
                }
                let minBound = hiDPI ? 600 : 320
                let width = max(minBound, min(maxLogical, (Int(reqW.rounded()) / 2) * 2))
                let height = max(minBound, min(maxLogical, (Int(reqH.rounded()) / 2) * 2))
                let refresh = max(30.0, min(120.0, req.refreshRate ?? 60.0))
                baseWidth = width
                baseHeight = height
                baseHiDPI = hiDPI
                baseRefresh = refresh
                let mode = (req.mode == "only") ? "only" : "beside"
                if let ttl = req.ttlSeconds, ttl >= 15, ttl <= 1800 {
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

                let currentActualMode = virtualDisplay.flatMap { CGDisplayCopyDisplayMode($0.displayID) }
                let desiredPixelW = hiDPI ? width * 2 : width
                let desiredPixelH = hiDPI ? height * 2 : height
                let actualMatches = currentActualMode != nil
                    && currentActualMode!.width == width
                    && currentActualMode!.height == height
                    && currentActualMode!.pixelWidth == desiredPixelW
                    && currentActualMode!.pixelHeight == desiredPixelH

                let needsModeUpdate = virtualDisplay == nil
                    || currentWidth != width
                    || currentHeight != height
                    || currentHiDPI != hiDPI
                    || !actualMatches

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
                        descriptor.serialNum = fixedSerialNumber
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
                hideDockRequested = req.hideDock ?? true
                autoFillWindowsEnabled = req.autoFillWindows ?? true
                applyDockPreferenceLocked(hide: hideDockRequested)
                applyDisplayArrangementLocked(mode: mode)
                pumpMainRunLoop(0.2)
                if let vID = virtualDisplay?.displayID {
                    // Re-assert HiDPI mode after display arrangement in case WindowServer reset it
                    selectBestModeLocked(displayID: vID, targetWidth: width, targetHeight: height, hiDPI: hiDPI)
                    pumpMainRunLoop(0.1)
                }
                if autoFillWindowsEnabled && AXIsProcessTrusted() {
                    fitAppWindowToVirtualDisplayLocked(pid: nil)
                }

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
        let desiredPixelW = hiDPI ? targetWidth * 2 : targetWidth
        let desiredPixelH = hiDPI ? targetHeight * 2 : targetHeight

        // WindowServer often takes 150-600ms after apply(settings) to synthesize the
        // HiDPI @2x CGDisplayMode. Poll until the exact HiDPI mode is published and active.
        let deadline = Date().addingTimeInterval(1.6)
        var lastLogicalFallback: CGDisplayMode? = nil
        while Date() < deadline {
            if let cur = CGDisplayCopyDisplayMode(displayID),
               cur.width == targetWidth && cur.height == targetHeight &&
               cur.pixelWidth == desiredPixelW && cur.pixelHeight == desiredPixelH {
                return
            }
            if let modes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode] {
                if let exactHiDPI = modes.first(where: {
                    $0.width == targetWidth && $0.height == targetHeight &&
                    $0.pixelWidth == desiredPixelW && $0.pixelHeight == desiredPixelH
                }) {
                    CGDisplaySetDisplayMode(displayID, exactHiDPI, nil)
                    pumpMainRunLoop(0.08)
                    if let cur = CGDisplayCopyDisplayMode(displayID),
                       cur.width == targetWidth && cur.height == targetHeight &&
                       cur.pixelWidth == desiredPixelW && cur.pixelHeight == desiredPixelH {
                        fputs("[yoseidesk-helper] selected HiDPI mode \(cur.width)x\(cur.height) (px \(cur.pixelWidth)x\(cur.pixelHeight))\n", stderr)
                        return
                    }
                }
                if lastLogicalFallback == nil {
                    lastLogicalFallback = modes.first {
                        $0.width == targetWidth && $0.height == targetHeight
                    }
                }
            }
            pumpMainRunLoop(0.06)
        }
        if let fallback = lastLogicalFallback {
            CGDisplaySetDisplayMode(displayID, fallback, nil)
        }
    }

    func destroy() -> DisplayResponse {
        onMain {
            destroyLocked()
            return snapshotLocked(message: "virtual display removed", ok: true)
        }
    }

    private func destroyLocked() {
        restoreDockPreferenceIfNeededLocked()
        autoreleasepool {
            restoreMainDisplayIfNeededLocked()
            virtualDisplay = nil
        }
        pendingWindowFitWorkItem?.cancel()
        pendingWindowFitWorkItem = nil
        isAdjustingForWindow = false
        currentWidth = 0
        currentHeight = 0
        baseWidth = 0
        baseHeight = 0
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

    private func applyDockPreferenceLocked(hide: Bool) {
        if hide {
            if savedDockAutoHide == nil {
                savedDockAutoHide = CoreDockBridge.isAutoHideEnabled
            }
            if !CoreDockBridge.isAutoHideEnabled {
                CoreDockBridge.setAutoHideEnabled(true)
            }
        } else {
            restoreDockPreferenceIfNeededLocked()
        }
    }

    private func restoreDockPreferenceIfNeededLocked() {
        guard let original = savedDockAutoHide else { return }
        savedDockAutoHide = nil
        if CoreDockBridge.isAutoHideEnabled != original {
            CoreDockBridge.setAutoHideEnabled(original)
        }
    }

    private func readAXWindowSize(_ window: AXUIElement) -> CGSize? {
        var val: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &val) == .success,
              let raw = val,
              CFGetTypeID(raw) == AXValueGetTypeID() else {
            return nil
        }
        var size = CGSize.zero
        guard AXValueGetValue(raw as! AXValue, .cgSize, &size) else { return nil }
        return size
    }

    private func setAXWindowFrame(_ window: AXUIElement, pos: CGPoint, size: CGSize) {
        var p = pos
        var sz = size
        if let posVal = AXValueCreate(.cgPoint, &p) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &sz) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
        }
        // Re-apply position after resize in case macOS clamped the window while resizing
        if let posVal = AXValueCreate(.cgPoint, &p) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal)
        }
    }

    @discardableResult
    private func applyVirtualModeInPlaceLocked(width: Int, height: Int, hiDPI: Bool) -> Bool {
        guard let existing = virtualDisplay else { return false }
        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = hiDPI ? 1 : 0
        var modes: [CGVirtualDisplayMode] = [
            CGVirtualDisplayMode(
                width: UInt(width),
                height: UInt(height),
                refreshRate: CGFloat(baseRefresh)
            )
        ]
        if hiDPI {
            modes.append(
                CGVirtualDisplayMode(
                    width: UInt(width * 2),
                    height: UInt(height * 2),
                    refreshRate: CGFloat(baseRefresh)
                )
            )
        }
        settings.modes = modes
        guard existing.apply(settings) else {
            fputs("[yoseidesk-helper] in-place window-fit mode switch failed for \(width)x\(height)\n", stderr)
            return false
        }
        currentWidth = width
        currentHeight = height
        currentHiDPI = hiDPI
        let vID = existing.displayID
        pumpMainRunLoop(0.10)
        selectBestModeLocked(displayID: vID, targetWidth: width, targetHeight: height, hiDPI: hiDPI)
        pumpMainRunLoop(0.08)
        fputs("[yoseidesk-helper] auto-fitted virtual display to \(width)x\(height) \(hiDPI ? "HiDPI" : "1x")\n", stderr)
        return true
    }

    private func axBoolAttr(_ el: AXUIElement, _ attr: String) -> Bool {
        var val: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &val) == .success,
              let n = val as? NSNumber else { return false }
        return n.boolValue
    }

    private func axStringAttr(_ el: AXUIElement, _ attr: String) -> String {
        var val: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, attr as CFString, &val) == .success,
              let str = val as? String else { return "" }
        return str
    }

    private func pickBestWindowLocked(for pid: pid_t) -> AXUIElement? {
        let appEl = AXUIElementCreateApplication(pid)
        var candidates: [AXUIElement] = []

        for attr in [kAXFocusedWindowAttribute as String, kAXMainWindowAttribute as String] {
            var val: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl, attr as CFString, &val) == .success,
               let raw = val, CFGetTypeID(raw) == AXUIElementGetTypeID() {
                candidates.append(raw as! AXUIElement)
            }
        }
        var windowsVal: CFTypeRef?
        if AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsVal) == .success,
           let arr = windowsVal as? [AXUIElement] {
            candidates.append(contentsOf: arr)
        }
        if candidates.isEmpty { return nil }

        // Deduplicate preserving order
        var unique: [AXUIElement] = []
        for c in candidates {
            if !unique.contains(where: { CFEqual($0, c) }) {
                unique.append(c)
            }
        }

        // Score windows: strongly prefer standard unminimized windows with real dimensions;
        // still allow minimized or fullscreen standard windows so we can restore them.
        var best: AXUIElement?
        var bestScore: Double = -1e9
        for w in unique {
            let subrole = axStringAttr(w, kAXSubroleAttribute as String)
            let isStandard = (subrole == (kAXStandardWindowSubrole as String)) || subrole.isEmpty
            // Skip transient sheets, popovers, dialogs, tooltips
            if !isStandard && subrole != "AXDialog" {
                continue
            }
            let minimized = axBoolAttr(w, kAXMinimizedAttribute as String)
            let sz = readAXWindowSize(w) ?? .zero
            let area = Double(sz.width * sz.height)
            if !minimized && sz.width < 120 && sz.height < 120 {
                continue
            }
            var score = area
            if isStandard { score += 10_000_000 }
            if !minimized { score += 1_000_000 }
            if score > bestScore {
                bestScore = score
                best = w
            }
        }
        return best
    }

    private func prepareAndRaiseWindowLocked(_ window: AXUIElement, app: NSRunningApplication) -> Bool {
        var needsDelay = false
        if axBoolAttr(window, kAXMinimizedAttribute as String) {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            fputs("[yoseidesk-helper] unminimized window for \(app.bundleIdentifier ?? "?")\n", stderr)
            needsDelay = true
        }
        if axBoolAttr(window, "AXFullScreen") {
            AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, kCFBooleanFalse)
            fputs("[yoseidesk-helper] exited native fullscreen for \(app.bundleIdentifier ?? "?")\n", stderr)
            needsDelay = true
        }
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        app.unhide()
        app.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        return needsDelay
    }

    private func fitAppWindowToVirtualDisplayLocked(pid: pid_t?) {
        guard !isAdjustingForWindow,
              AXIsProcessTrusted(),
              let vID = virtualDisplay?.displayID else { return }
        let targetApp = pid.flatMap { NSRunningApplication(processIdentifier: $0) }
            ?? NSWorkspace.shared.frontmostApplication
        guard let app = targetApp, app.activationPolicy == .regular else { return }
        let bounds = CGDisplayBounds(vID)
        guard bounds.width >= 300, bounds.height >= 300 else { return }
        guard let window = pickBestWindowLocked(for: app.processIdentifier) else { return }

        pendingWindowFitWorkItem?.cancel()
        pendingWindowFitWorkItem = nil

        let needsTransitionDelay = prepareAndRaiseWindowLocked(window, app: app)

        let menuBarInset: CGFloat = 28.0
        let bW = baseWidth > 0 ? baseWidth : Int(bounds.width)
        let bH = baseHeight > 0 ? baseHeight : Int(bounds.height)
        let baseTargetH = max(200.0, CGFloat(bH) - menuBarInset)
        let basePos = CGPoint(x: bounds.origin.x, y: bounds.origin.y + menuBarInset)
        let baseSize = CGSize(width: CGFloat(bW), height: baseTargetH)

        if !needsTransitionDelay {
            // Attempt to fit the window to the user's baseline iPhone-scaled display size first.
            setAXWindowFrame(window, pos: basePos, size: baseSize)
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)

            let isCurrentlyExpanded = (currentWidth != bW || currentHeight != bH || currentHiDPI != baseHiDPI)
            if !isCurrentlyExpanded,
               let actual = readAXWindowSize(window),
               actual.width <= CGFloat(bW) + 14.0,
               actual.height <= baseTargetH + 14.0 {
                // Fits cleanly inside baseline display — zero mode switch needed.
                return
            }
        }

        // Wait briefly for async layout / unminimize / fullscreen exit, then adapt & raise.
        let targetPid = app.processIdentifier
        let settleDelay: TimeInterval = needsTransitionDelay ? 0.55 : 0.12
        let work = DispatchWorkItem { [weak self] in
            guard let self = self,
                  !self.isAdjustingForWindow,
                  self.virtualDisplay != nil,
                  self.autoFillWindowsEnabled,
                  AXIsProcessTrusted() else { return }
            if let front = NSWorkspace.shared.frontmostApplication,
               front.processIdentifier != targetPid {
                return
            }
            guard let vIDNow = self.virtualDisplay?.displayID,
                  let appNow = NSRunningApplication(processIdentifier: targetPid),
                  let winNow = self.pickBestWindowLocked(for: targetPid) else { return }
            let boundsNow = CGDisplayBounds(vIDNow)
            let bWNow = self.baseWidth > 0 ? self.baseWidth : Int(boundsNow.width)
            let bHNow = self.baseHeight > 0 ? self.baseHeight : Int(boundsNow.height)
            let baseTargetHNow = max(200.0, CGFloat(bHNow) - menuBarInset)

            // Re-assert baseline size once in case the app was still moving across displays.
            self.setAXWindowFrame(
                winNow,
                pos: CGPoint(x: boundsNow.origin.x, y: boundsNow.origin.y + menuBarInset),
                size: CGSize(width: CGFloat(bWNow), height: baseTargetHNow)
            )
            AXUIElementSetAttributeValue(winNow, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(winNow, kAXRaiseAction as CFString)
            appNow.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            guard let actual = self.readAXWindowSize(winNow) else { return }

            let overflowsBase = actual.width > CGFloat(bWNow) + 16.0
                || actual.height > baseTargetHNow + 16.0

            if overflowsBase {
                // Proportionally scale up the virtual display (preserving exact iPhone aspect ratio)
                // so the non-collapsible window fits 100% inside the iPhone screen with zero clipping.
                let winW = min(Double(actual.width), 1600.0)
                let winH = min(Double(actual.height) + Double(menuBarInset), 2800.0)
                let scaleK = max(winW / Double(bWNow), winH / Double(bHNow))
                var desiredW = Double(bWNow) * scaleK
                var desiredH = Double(bHNow) * scaleK
                let useHiDPI = self.baseHiDPI && max(desiredW, desiredH) <= 1920.0
                let maxLogical = useHiDPI ? 1920.0 : 3840.0
                if max(desiredW, desiredH) > maxLogical {
                    let clampK = maxLogical / max(desiredW, desiredH)
                    desiredW *= clampK
                    desiredH *= clampK
                }
                let targetW = max(bWNow, Int(ceil(desiredW / 2.0)) * 2)
                let targetH = max(bHNow, Int(ceil(desiredH / 2.0)) * 2)

                let needsSwitch = abs(targetW - self.currentWidth) > 16
                    || abs(targetH - self.currentHeight) > 16
                    || useHiDPI != self.currentHiDPI
                if needsSwitch {
                    self.isAdjustingForWindow = true
                    _ = self.applyVirtualModeInPlaceLocked(width: targetW, height: targetH, hiDPI: useHiDPI)
                    self.isAdjustingForWindow = false
                }
                let fittedBounds = CGDisplayBounds(vIDNow)
                self.setAXWindowFrame(
                    winNow,
                    pos: CGPoint(x: fittedBounds.origin.x, y: fittedBounds.origin.y + menuBarInset),
                    size: CGSize(width: fittedBounds.width, height: max(200.0, fittedBounds.height - menuBarInset))
                )
                AXUIElementPerformAction(winNow, kAXRaiseAction as CFString)
            } else if self.currentWidth != bWNow || self.currentHeight != bHNow || self.currentHiDPI != self.baseHiDPI {
                // App collapses cleanly into baseline — restore crisp baseline display scale.
                self.isAdjustingForWindow = true
                _ = self.applyVirtualModeInPlaceLocked(width: bWNow, height: bHNow, hiDPI: self.baseHiDPI)
                self.isAdjustingForWindow = false
                let restoredBounds = CGDisplayBounds(vIDNow)
                self.setAXWindowFrame(
                    winNow,
                    pos: CGPoint(x: restoredBounds.origin.x, y: restoredBounds.origin.y + menuBarInset),
                    size: CGSize(width: restoredBounds.width, height: max(200.0, restoredBounds.height - menuBarInset))
                )
                AXUIElementPerformAction(winNow, kAXRaiseAction as CFString)
            }
        }
        pendingWindowFitWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + settleDelay, execute: work)
    }

    func fillFrontWindow() -> DisplayResponse {
        onMain {
            if !AXIsProcessTrusted() {
                return snapshotLocked(message: "Accessibility permission required for window auto-fill", ok: false)
            }
            fitAppWindowToVirtualDisplayLocked(pid: nil)
            return snapshotLocked(message: "window fitted", ok: true)
        }
    }

    func queryFocusedInput() -> FocusResponse {
        return onMain {
            let trusted = AXIsProcessTrusted()
            let frontApp = NSWorkspace.shared.frontmostApplication
            let bundleId = frontApp?.bundleIdentifier ?? ""
            guard trusted else {
                return FocusResponse(
                    ok: true,
                    accessibilityGranted: false,
                    isTextInput: false,
                    role: "",
                    subrole: "",
                    appBundleId: bundleId,
                    elementId: ""
                )
            }

            // Enable Chromium/Electron manual accessibility once per PID so
            // web/editor inputs (Antigravity, T3 Code, VS Code, Chrome) report
            // AXTextArea / AXTextField / AXEditable cleanly.
            if let pid = frontApp?.processIdentifier, !axEnabledPids.contains(pid) {
                let appEl = AXUIElementCreateApplication(pid)
                AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
                axEnabledPids.insert(pid)
            }

            let systemWide = AXUIElementCreateSystemWide()
            var focusedObj: CFTypeRef?
            var err = AXUIElementCopyAttributeValue(
                systemWide,
                kAXFocusedUIElementAttribute as CFString,
                &focusedObj
            )
            if err != .success || focusedObj == nil, let pid = frontApp?.processIdentifier {
                let appEl = AXUIElementCreateApplication(pid)
                err = AXUIElementCopyAttributeValue(
                    appEl,
                    kAXFocusedUIElementAttribute as CFString,
                    &focusedObj
                )
            }
            guard err == .success, let rawEl = focusedObj else {
                return FocusResponse(
                    ok: true,
                    accessibilityGranted: true,
                    isTextInput: false,
                    role: "",
                    subrole: "",
                    appBundleId: bundleId,
                    elementId: ""
                )
            }

            let axEl = rawEl as! AXUIElement
            func strAttr(_ el: AXUIElement, _ name: String) -> String {
                var val: CFTypeRef?
                guard AXUIElementCopyAttributeValue(el, name as CFString, &val) == .success,
                      let s = val as? String else { return "" }
                return s
            }
            func boolAttr(_ el: AXUIElement, _ name: String) -> Bool? {
                var val: CFTypeRef?
                guard AXUIElementCopyAttributeValue(el, name as CFString, &val) == .success,
                      let n = val as? NSNumber else { return nil }
                return n.boolValue
            }
            func isSettable(_ el: AXUIElement, _ name: String) -> Bool {
                var settable: DarwinBoolean = false
                let e = AXUIElementIsAttributeSettable(el, name as CFString, &settable)
                return e == .success && settable.boolValue
            }
            func checkEditable(_ el: AXUIElement) -> (Bool, String, String) {
                let role = strAttr(el, kAXRoleAttribute as String)
                let subrole = strAttr(el, kAXSubroleAttribute as String)
                if boolAttr(el, kAXEnabledAttribute as String) == false {
                    return (false, role, subrole)
                }
                if boolAttr(el, "AXEditable") == true {
                    return (true, role, subrole)
                }
                if role == "AXTextField" || role == "AXSearchField" ||
                   role == "AXSecureTextField" || role == "AXComboBox" {
                    return (true, role, subrole)
                }
                if role == "AXTextArea" {
                    // Distinguish editable text areas (editors, prompt boxes, Terminal)
                    // from read-only scrollable logs/documents.
                    let editable = isSettable(el, kAXValueAttribute as String) ||
                                   isSettable(el, kAXSelectedTextAttribute as String)
                    return (editable, role, subrole)
                }
                if subrole == "AXSearchField" || subrole == "AXSecureTextField" {
                    return (true, role, subrole)
                }
                return (false, role, subrole)
            }

            var (isInput, role, subrole) = checkEditable(axEl)
            // Walk up 1 parent if focus landed on a text leaf inside a contenteditable/text input
            if !isInput && (role == "AXStaticText" || role == "AXGroup" || role == "AXWebArea") {
                var parentObj: CFTypeRef?
                if AXUIElementCopyAttributeValue(axEl, kAXParentAttribute as CFString, &parentObj) == .success,
                   let pRaw = parentObj {
                    let parentEl = pRaw as! AXUIElement
                    let (pInput, pRole, pSubrole) = checkEditable(parentEl)
                    if pInput {
                        isInput = true
                        role = pRole
                        subrole = pSubrole
                    }
                }
            }

            var posStr = ""
            var posObj: CFTypeRef?
            if AXUIElementCopyAttributeValue(axEl, kAXPositionAttribute as CFString, &posObj) == .success,
               let pVal = posObj {
                var pt = CGPoint.zero
                if AXValueGetValue(pVal as! AXValue, .cgPoint, &pt) {
                    posStr = "\(Int(pt.x))x\(Int(pt.y))"
                }
            }
            let elementId = "\(bundleId)|\(role)|\(subrole)|\(posStr)"
            return FocusResponse(
                ok: true,
                accessibilityGranted: true,
                isTextInput: isInput,
                role: role,
                subrole: subrole,
                appBundleId: bundleId,
                elementId: elementId
            )
        }
    }

    func openAccessibilitySettings() -> DisplayResponse {
        onMain {
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
            return snapshotLocked(message: "opened accessibility settings", ok: true)
        }
    }

    private func iconBase64Locked(forAppURL url: URL, bundleId: String) -> String? {
        if let cached = iconCache[bundleId] {
            return cached
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        let targetPx = 64
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: targetPx,
            pixelsHigh: targetPx,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: targetPx, height: targetPx)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        icon.draw(
            in: NSRect(x: 0, y: 0, width: targetPx, height: targetPx),
            from: .zero,
            operation: .copy,
            fraction: 1.0
        )
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        let b64 = png.base64EncodedString()
        iconCache[bundleId] = b64
        return b64
    }

    private func pinnedDockAppURLsLocked() -> [URL] {
        let plistPath = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Preferences/com.apple.dock.plist")
        guard let dict = NSDictionary(contentsOfFile: plistPath),
              let persistent = dict["persistent-apps"] as? [[String: Any]] else {
            return []
        }
        var urls: [URL] = []
        for entry in persistent {
            if let tileData = entry["tile-data"] as? [String: Any],
               let fileData = tileData["file-data"] as? [String: Any],
               let urlStr = fileData["_CFURLString"] as? String,
               let url = URL(string: urlStr) {
                urls.append(url)
            }
        }
        return urls
    }

    func listApps() -> AppsResponse {
        onMain {
            var items: [MacAppItem] = []
            var seen: Set<String> = []

            let runningApps = NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular && $0.bundleIdentifier != nil
            }
            let runningByBundle = Dictionary(
                runningApps.compactMap { app -> (String, NSRunningApplication)? in
                    guard let bid = app.bundleIdentifier else { return nil }
                    return (bid, app)
                },
                uniquingKeysWith: { first, _ in first }
            )

            // 1. Finder always first (matches native macOS Dock; order never jumps on click)
            if let finder = runningByBundle["com.apple.finder"],
               let url = finder.bundleURL {
                seen.insert("com.apple.finder")
                items.append(MacAppItem(
                    name: finder.localizedName ?? "Finder",
                    bundleId: "com.apple.finder",
                    running: true,
                    active: finder.isActive,
                    iconBase64: iconBase64Locked(forAppURL: url, bundleId: "com.apple.finder")
                ))
            }

            // 2. Pinned macOS Dock apps in their exact user-configured order
            for url in pinnedDockAppURLsLocked() {
                if items.count >= 28 { break }
                guard let bundle = Bundle(url: url),
                      let bid = bundle.bundleIdentifier,
                      !seen.contains(bid) else { continue }
                seen.insert(bid)
                let running = runningByBundle[bid]
                let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                let icon = iconBase64Locked(forAppURL: url, bundleId: bid)
                items.append(MacAppItem(
                    name: name,
                    bundleId: bid,
                    running: running != nil,
                    active: running?.isActive ?? false,
                    iconBase64: icon
                ))
            }

            // 3. Extra running apps not pinned in Dock, sorted stably alphabetically (never by active state)
            let extraRunning = runningApps
                .filter { app in
                    guard let bid = app.bundleIdentifier else { return false }
                    return !seen.contains(bid)
                }
                .sorted { a, b in
                    let na = (a.localizedName ?? a.bundleIdentifier ?? "").lowercased()
                    let nb = (b.localizedName ?? b.bundleIdentifier ?? "").lowercased()
                    if na != nb { return na < nb }
                    return (a.bundleIdentifier ?? "") < (b.bundleIdentifier ?? "")
                }

            for app in extraRunning {
                if items.count >= 32 { break }
                guard let bid = app.bundleIdentifier, !seen.contains(bid) else { continue }
                seen.insert(bid)
                let icon = app.bundleURL.flatMap { iconBase64Locked(forAppURL: $0, bundleId: bid) }
                items.append(MacAppItem(
                    name: app.localizedName ?? bid,
                    bundleId: bid,
                    running: true,
                    active: app.isActive,
                    iconBase64: icon
                ))
            }

            return AppsResponse(
                ok: true,
                apps: items,
                accessibilityGranted: AXIsProcessTrusted(),
                dockHidden: CoreDockBridge.isAutoHideEnabled,
                autoFillWindows: autoFillWindowsEnabled
            )
        }
    }

    func activateApp(_ req: ActivateAppRequest) -> DisplayResponse {
        onMain {
            let shouldFill = req.fillScreen ?? autoFillWindowsEnabled
            let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == req.bundleId })
            let appURL = running?.bundleURL ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: req.bundleId)

            func scheduleFit(pid: pid_t, delays: [TimeInterval]) {
                guard shouldFill && virtualDisplay != nil && AXIsProcessTrusted() else { return }
                for d in delays {
                    DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
                        guard let self = self, self.virtualDisplay != nil else { return }
                        if let front = NSWorkspace.shared.frontmostApplication,
                           front.processIdentifier != pid {
                            return
                        }
                        self.fitAppWindowToVirtualDisplayLocked(pid: pid)
                    }
                }
            }

            if let running = running {
                let pid = running.processIdentifier
                running.unhide()
                running.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])

                let hasWindow = AXIsProcessTrusted() && pickBestWindowLocked(for: pid) != nil
                if !hasWindow, let url = appURL {
                    // Send macOS reopen (rapp) just like clicking the real Dock icon so apps
                    // with all windows closed (Chrome, ChatGPT, Finder, Safari) open a window.
                    fputs("[yoseidesk-helper] reopening \(req.bundleId) (no visible window)\n", stderr)
                    let config = NSWorkspace.OpenConfiguration()
                    config.activates = true
                    NSWorkspace.shared.openApplication(at: url, configuration: config) { [weak self] app, _ in
                        let targetPid = app?.processIdentifier ?? pid
                        DispatchQueue.main.async {
                            if let self = self, shouldFill && self.virtualDisplay != nil && AXIsProcessTrusted() {
                                for d in [0.22, 0.65] {
                                    DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
                                        self?.fitAppWindowToVirtualDisplayLocked(pid: targetPid)
                                    }
                                }
                            }
                        }
                    }
                } else {
                    scheduleFit(pid: pid, delays: [0.06, 0.30])
                }
                return snapshotLocked(message: "activated \(req.bundleId)", ok: true)
            }

            if let appURL = appURL {
                fputs("[yoseidesk-helper] launching \(req.bundleId)\n", stderr)
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: appURL, configuration: config) { [weak self] app, _ in
                    guard let self = self, shouldFill, let pid = app?.processIdentifier else { return }
                    for d in [0.45, 1.1] {
                        DispatchQueue.main.asyncAfter(deadline: .now() + d) { [weak self] in
                            guard let self = self, self.virtualDisplay != nil && AXIsProcessTrusted() else { return }
                            self.fitAppWindowToVirtualDisplayLocked(pid: pid)
                        }
                    }
                }
                return snapshotLocked(message: "launching \(req.bundleId)", ok: true)
            }
            return snapshotLocked(message: "app not found: \(req.bundleId)", ok: false)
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
            displays: displays,
            accessibilityGranted: AXIsProcessTrusted(),
            dockHidden: CoreDockBridge.isAutoHideEnabled,
            autoFillWindows: autoFillWindowsEnabled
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

        case ("GET", "/apps"):
            let appsResp = manager.listApps()
            let json = (try? encoder.encode(appsResp)) ?? Data("{\"ok\":false,\"apps\":[]}".utf8)
            result = ("200 OK", json)

        case ("POST", "/apps/activate"):
            if let req = try? JSONDecoder().decode(ActivateAppRequest.self, from: bodyData) {
                let resp = manager.activateApp(req)
                result = encode(resp, status: resp.ok ? "200 OK" : "404 Not Found")
            } else {
                result = encode(manager.snapshot(message: "Invalid JSON body", ok: false), status: "400 Bad Request")
            }

        case ("POST", "/window/fill"):
            let resp = manager.fillFrontWindow()
            result = encode(resp, status: resp.ok ? "200 OK" : "403 Forbidden")

        case ("GET", "/focus"):
            let data = (try? encoder.encode(manager.queryFocusedInput())) ?? Data("{}".utf8)
            result = ("200 OK", data)

        case ("POST", "/accessibility/open"):
            result = encode(manager.openAccessibilitySettings())

        default:
            result = encode(manager.snapshot(message: "Not found", ok: false), status: "404 Not Found")
        }
        if path != "/health" && path != "/heartbeat" && path != "/focus" {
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
