// Buddy — Perch.swift
// Where Buddy can stand. All coordinates are top-left global (CG) points.
//
// Window-edge perches need NO permission: CGWindowList gives every window's owner, pid and bounds
// without Screen Recording (only titles need it, and we never read titles).
// Element perches (full screen: the top of a text box, a toolbar) need Accessibility for Buddy.app;
// until he grants it, full screen falls back to a quiet corner.

import AppKit
import ApplicationServices

struct Perch: Equatable {
    var y: CGFloat            // the line Buddy's feet stand on
    var minX: CGFloat         // range for Buddy's centre
    var maxX: CGFloat
    var windowID: Int = 0     // the window it rides on (0 = none: a corner or an element)
    var kind = "window"       // window | element | corner
    var winX: CGFloat = 0     // that window's left edge when the perch was made (to ride along)
    var winY: CGFloat = 0     // …and its top edge (an element perch sits lower down inside the window)
}

let BODY_W = 16 * PIXEL, BODY_H = 12 * PIXEL // Clawd himself: ~16x11 art px → about 32 x 22 pt

// Things that are never a perch (overlays, system chrome, ourselves).
let IGNORE_OWNERS: Set<String> = [
    "buddy", "window server", "dock", "control centre", "control center",
    "notification centre", "notification center", "systemuiserver", "spotlight", "screencaptureui",
]

func primaryHeight() -> CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

// NSScreen frames in CG (top-left) coordinates.
func cgFrame(_ s: NSScreen) -> CGRect {
    CGRect(x: s.frame.minX, y: primaryHeight() - s.frame.maxY, width: s.frame.width, height: s.frame.height)
}
func cgVisible(_ s: NSScreen) -> CGRect {
    CGRect(x: s.visibleFrame.minX, y: primaryHeight() - s.visibleFrame.maxY, width: s.visibleFrame.width, height: s.visibleFrame.height)
}
func screenAt(_ p: CGPoint) -> NSScreen? {
    NSScreen.screens.first(where: { cgFrame($0).contains(p) }) ?? NSScreen.main
}

struct Win { let id: Int; let pid: pid_t; let owner: String; let rect: CGRect }

func frontWindow() -> Win? {
    guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
    if IGNORE_OWNERS.contains((app.localizedName ?? "").lowercased()) { return nil }
    let pid = app.processIdentifier
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
    for w in list {   // front to back: the first normal window of the front app
        guard (w[kCGWindowOwnerPID as String] as? Int).map({ pid_t($0) }) == pid,
              (w[kCGWindowLayer as String] as? Int) == 0,
              (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
              let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
        let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
        if r.width < 160 || r.height < 100 { continue }
        return Win(id: w[kCGWindowNumber as String] as? Int ?? 0, pid: pid, owner: app.localizedName ?? "", rect: r)
    }
    return nil
}

// Cheap per-tick check of one window's bounds (nil = gone / off screen).
func windowRect(_ id: Int) -> CGRect? {
    guard id > 0, let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(id)) as? [[String: Any]],
          let w = list.first, (w[kCGWindowIsOnscreen as String] as? Bool) ?? false,
          let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { return nil }
    return CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
}

func isFullScreen(_ r: CGRect) -> Bool {
    guard let s = screenAt(CGPoint(x: r.midX, y: r.midY)) else { return false }
    let f = cgFrame(s)
    return abs(r.minX - f.minX) < 2 && abs(r.minY - f.minY) < 2 && abs(r.width - f.width) < 2 && abs(r.height - f.height) < 2
}

// Sitting on the bottom of the screen, near the right corner (also used when no window is up).
func cornerPerch(on s: NSScreen?) -> Perch {
    let v = cgVisible(s ?? NSScreen.main!)
    return Perch(y: v.maxY, minX: v.maxX - 140, maxX: v.maxX - 30, kind: "corner")
}

// The top edge of a window, kept out of the menu bar's busy ends.
func windowPerch(_ w: Win) -> Perch? {
    guard let s = screenAt(CGPoint(x: w.rect.midX, y: w.rect.midY)) else { return nil }
    let screen = cgFrame(s), vis = cgVisible(s)
    var minX = w.rect.minX + BODY_W / 2 + 6, maxX = w.rect.maxX - BODY_W / 2 - 6
    // Standing on top of the window means drawing ABOVE it. If that would overlap the menu bar
    // (a maximised window), only use the quiet middle stretch of the bar, never its menus/icons.
    if w.rect.minY - BODY_H < vis.minY {
        minX = max(minX, screen.minX + screen.width * 0.36)
        maxX = min(maxX, screen.minX + screen.width * 0.58)
    }
    if w.rect.minY - BODY_H < screen.minY - 0.5 { return nil }  // no room above at all
    if maxX - minX < 20 { return nil }
    return Perch(y: w.rect.minY, minX: minX, maxX: maxX, windowID: w.id, kind: "window", winX: w.rect.minX, winY: w.rect.minY)
}

// ---- element perches (Accessibility) ----
func hasAX() -> Bool { AXIsProcessTrusted() }

private func axRect(_ el: AXUIElement) -> CGRect? {
    var pv: AnyObject?, sv: AnyObject?
    guard AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &pv) == .success,
          AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &sv) == .success else { return nil }
    var p = CGPoint.zero, s = CGSize.zero
    AXValueGetValue(pv as! AXValue, .cgPoint, &p); AXValueGetValue(sv as! AXValue, .cgSize, &s)
    return CGRect(origin: p, size: s)
}

// Chromium/Electron apps (the Claude app, Slack, VS Code…) only build their accessibility tree when
// asked. AXManualAccessibility is the documented, screen-reader-free way to ask. Once per app.
private var askedManualAX = Set<pid_t>()
private func wakeElectronAX(_ app: AXUIElement, pid: pid_t) {
    guard !askedManualAX.contains(pid) else { return }
    askedManualAX.insert(pid)
    guard let url = NSRunningApplication(processIdentifier: pid)?.bundleURL,
          FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path)
    else { return }
    AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
}

private func role(_ el: AXUIElement) -> String {
    var rv: AnyObject?
    return AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &rv) == .success ? (rv as? String ?? "") : ""
}

// Geometry only: roles + frames of text boxes / toolbars in the front window. Never reads text.
// First the focused text box (where he types: cheap and exact), else a bounded search of the
// window (≤ 1500 elements, depth ≤ 30, ~0.5 s). Run off the main thread.
func elementPerch(pid: pid_t, in win: CGRect) -> Perch? {
    guard hasAX() else { return nil }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.25)
    wakeElectronAX(app, pid: pid)
    let textRoles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox"]
    func ok(_ r: CGRect) -> Bool { r.width >= 140 && r.height >= 14 && win.insetBy(dx: -2, dy: -2).contains(r) && r.minY - BODY_H > win.minY + 24 }
    var pick: CGRect?
    var fv: AnyObject?
    if AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &fv) == .success, let f = fv,
       CFGetTypeID(f) == AXUIElementGetTypeID() {
        let el = f as! AXUIElement
        if textRoles.contains(role(el)), let r = axRect(el), ok(r) { pick = r }
    }
    if pick == nil {
        var fw: AnyObject?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &fw) == .success,
              let root = fw, CFGetTypeID(root) == AXUIElementGetTypeID() else { return nil }
        let deadline = Date().addingTimeInterval(0.5)
        var queue: [(AXUIElement, Int)] = [(root as! AXUIElement, 0)]
        var head = 0
        var fields: [CGRect] = [], bars: [CGRect] = []
        while head < queue.count && head < 1500 && Date() < deadline {
            let (el, depth) = queue[head]; head += 1
            let rl = role(el)
            if textRoles.contains(rl) || rl == "AXToolbar" {
                if let r = axRect(el), ok(r) { if rl == "AXToolbar" { bars.append(r) } else { fields.append(r) } }
            }
            if depth < 30 {
                var cv: AnyObject?
                if AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &cv) == .success, let kids = cv as? [AXUIElement] {
                    for k in kids.prefix(80) { queue.append((k, depth + 1)) }
                }
            }
        }
        // the lowest wide text box (usually the one he types in), else the top toolbar
        pick = fields.max(by: { $0.maxY < $1.maxY }) ?? bars.min(by: { $0.minY < $1.minY })
    }
    guard let r = pick else { return nil }
    // its top edge, at the right-hand end (like the Claude app's own Clawd on the prompt box)
    return Perch(y: r.minY, minX: max(r.minX + BODY_W, r.maxX - 70), maxX: r.maxX - BODY_W / 2 - 10, kind: "element",
                 winX: win.minX, winY: win.minY)
}

// ---- landing after a throw or drop: the first visible window top edge below (x, y) ----
// Any app's window counts (he chose where to throw him). An edge only counts where nothing in front
// covers it. Fallback: the bottom of the screen's visible area (the Dock's top).
// Test hook (Debug.swift "stage"): pretend these are the only windows, so README GIFs are repeatable.
var STAGE_WINDOWS: [CGRect] = []

func perchBelow(x: CGFloat, y: CGFloat) -> Perch {
    if !STAGE_WINDOWS.isEmpty {
        let hits = STAGE_WINDOWS.filter { x > $0.minX + BODY_W / 2 + 4 && x < $0.maxX - BODY_W / 2 - 4 && $0.minY >= y - 1 }
        if let r = hits.min(by: { $0.minY < $1.minY }) {
            return Perch(y: r.minY, minX: r.minX + BODY_W / 2 + 6, maxX: r.maxX - BODY_W / 2 - 6, kind: "window", winX: r.minX, winY: r.minY)
        }
    }
    let s = screenAt(CGPoint(x: x, y: max(y, 0))) ?? NSScreen.main!
    var best: Perch? = nil
    if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
        var front: [CGRect] = []          // windows in front of the one being looked at
        for w in list {
            let owner = (w[kCGWindowOwnerName as String] as? String ?? "").lowercased()
            guard let b = w[kCGWindowBounds as String] as? [String: CGFloat] else { continue }
            let r = CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: b["Width"] ?? 0, height: b["Height"] ?? 0)
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            let alpha = w[kCGWindowAlpha as String] as? Double ?? 1
            if IGNORE_OWNERS.contains(owner) || alpha < 0.05 { continue }
            defer { if layer >= 0 && layer < 1000 { front.append(r) } }
            guard layer == 0, r.width >= 160, r.height >= 100 else { continue }
            guard x > r.minX + BODY_W / 2 + 4, x < r.maxX - BODY_W / 2 - 4, r.minY >= y - 1 else { continue }
            let above = CGPoint(x: x, y: r.minY - 3), on = CGPoint(x: x, y: r.minY + 3)
            if front.contains(where: { $0.contains(above) || $0.contains(on) }) { continue }
            if best == nil || r.minY < best!.y {
                best = Perch(y: r.minY, minX: r.minX + BODY_W / 2 + 6, maxX: r.maxX - BODY_W / 2 - 6,
                             windowID: w[kCGWindowNumber as String] as? Int ?? 0, kind: "window", winX: r.minX, winY: r.minY)
            }
        }
    }
    if let b = best { return b }
    let v = cgVisible(s)
    return Perch(y: v.maxY, minX: v.minX + 30, maxX: v.maxX - 30, kind: "corner")
}
