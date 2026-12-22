// Buddy — Buddy.swift
// A tiny Clawd who lives on the top edge of the window you're using (or, with Accessibility, on the
// top edge of the box you type in). Clicks pass through everywhere except Clawd's own pixels. There
// you can click him, pick him up and throw him. He never takes keyboard focus, is hidden from screen
// shares, recordings and screenshots, and is event-driven: nothing runs while he just stands there.
//
// Motion (round 4): position is driven by the display's refresh (CADisplayLink), physics runs on a
// fixed 240 Hz step with interpolation, and the window moves on the device-pixel grid. Only the sprite
// frames are stepped; Clawd himself always stays on his own art-pixel grid.

import AppKit
import QuartzCore
import Carbon.HIToolbox

let IDLE_MIN: Double = 14, IDLE_MAX: Double = 32     // seconds between little idle moments (gentle)
let WALK_SPEED: CGFloat = 45                          // pt/s
let CHUTE_SPEED: CGFloat = 190                        // parachute descent, pt/s (18 Dec: 85 too slow, 240 a touch fast)
let GRAVITY: CGFloat = 2400                           // pt/s² when thrown downwards
let FLING_TAU: CGFloat = 0.22                         // s: how fast a throw's speed bleeds off (air drag)
let GLIDE_SPEED: CGFloat = 650                        // pt/s along the glide
let THROW_MIN_SPEED: CGFloat = 300                    // slower than this on release = a gentle drop
let RELEASE_WINDOW: Double = 0.07                     // release velocity from the last 70 ms of the drag
let NEAR: CGFloat = 60                                // pointer this close: he looks at it
let LINGER_STEP_ASIDE: Double = 4                     // pointer parked on him this long → he steps aside
let STEP: Double = 1.0 / 240                          // physics step
let HIDE_FROM_CAPTURE = ProcessInfo.processInfo.environment["BUDDY_CAPTURE"] != "1"
// Optional extra folder of logs to watch (logs/hand/<day>.log, logs/sessions/<y>/<m>/<d>/). Claude Code's own
// transcripts in ~/.claude/projects are always watched.
let WATCH_ROOT = ProcessInfo.processInfo.environment["BUDDY_WATCH_ROOT"]
let CLAUDE_PROJECTS = (NSHomeDirectory() as NSString).appendingPathComponent(".claude/projects")

// A panel that never becomes key or main: clicking Buddy never takes focus from his app.
final class BuddyPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class BuddyView: NSView {
    weak var buddy: Buddy?
    var cell: CGImage?
    var mirrored = false
    var chute = false, chuteShift = 0, chuteTilt = 0   // swinging canopy: sideways shift + tilt, art px
    var chuteOpen: CGFloat = 1            // 0 packed bundle … 1 full dome (grows every frame, as in the Claude app)
    var chuteLand: CGFloat = -1           // seconds since a parachute touchdown (-1: not landing)
    var glider = false, bank = 0          // bank: -2…2 rows of tilt
    var wingOut: CGFloat = 1              // glide suit wings: 0 folded … 1 spread
    var gogglesUp = false                 // after a glide: goggles pushed up on his forehead
    var squash = 0                        // glide touchdown: 1 wide squash, 2 narrow squash (drawn instead of the cell)
    var thrust = false, thrustPhase = 0
    var flameLean: CGFloat = 0            // flames trail away from his sideways motion (screen space, -1…1)
    var flameLen: CGFloat = 6             // flame length in art px: long at takeoff, short stubs as he arrives
    var laptop = -1, keys = 0             // laptop stage (-1 none, 0 closed, 1 half, 2 open), key flicker
    var sleepStart: Double = -1           // asleep since (CACurrentMediaTime); -1 awake. Floating Zs
    var head: (y: Int, x0: Int, x1: Int)? // top of his head in the current cell (where the Zs start)
    var hands: (Int, Int, Int) = (12, 31, 12)
    var cellW = 44, cellH = 34
    override var isFlipped: Bool { true }             // art coords: row 0 at the top
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var cellRect: CGRect { CGRect(x: 0, y: CGFloat(CHUTE_ROWS) * PIXEL, width: CGFloat(cellW) * PIXEL, height: CGFloat(cellH) * PIXEL) }

    override func draw(_ r: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.interpolationQuality = .none
        if chute { drawChute() }
        if laptop >= 0 { drawLaptop() }
        if chuteLand >= 0 { drawChuteLanding(over: false) }
        if glider { drawSuit() }
        else if squash > 0 {
            for (i, row) in (squash == 1 ? SQUASH_WIDE : SQUASH_NARROW).enumerated() {
                for (x, ch) in row.enumerated() { if let c = PALETTE[ch] { cpx(x, SQUASH_TOP + i, c) } }
            }
        }
        else if let c = cell { blit(c, cellRect, ctx) }
        if sleepStart >= 0, let h = head { drawSleep(h) }
        if chuteLand >= 0 { drawChuteLanding(over: true) }
        if gogglesUp && !glider { drawGogglesUp() }
        if thrust { drawRockets() }
    }

    func blit(_ c: CGImage, _ dst: CGRect, _ ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: mirrored ? dst.maxX : dst.minX, y: dst.maxY)
        ctx.scaleBy(x: mirrored ? -1 : 1, y: -1)
        ctx.draw(c, in: CGRect(x: 0, y: 0, width: dst.width, height: dst.height))
        ctx.restoreGState()
    }

    func px(_ x: Int, _ y: Int, _ color: NSColor) {
        color.setFill()
        NSRect(x: CGFloat(x) * PIXEL, y: CGFloat(y) * PIXEL, width: PIXEL, height: PIXEL).fill()
    }

    // Asleep: a Z drifts up off his head every 1.6 s. It sways, grows from small to big and fades
    // out near the top. (A nightcap was tried on 18 Dec and dropped: he liked him plain.)
    func drawSleep(_ h: (y: Int, x0: Int, x1: Int)) {
        let t = CACurrentMediaTime() - sleepStart - 0.6, every = 1.6, life = 4.4
        guard t >= 0 else { return }
        let newest = Int(t / every), oldest = max(0, Int(ceil((t - life) / every)))
        guard oldest <= newest else { return }
        for i in oldest...newest {
            let age = t - Double(i) * every, u = age / life
            guard age >= 0, u < 1 else { continue }
            let glyph = ZEDS[u < 0.3 ? 0 : (u < 0.62 ? 1 : 2)], n = glyph.count
            let sway = Int((sin(age * 2.2 + Double(i) * 1.7) * 1.2).rounded())
            let x = min(cellW - n, h.x1 + Int(u * 8) + sway)          // drifts out to the front, swaying
            let bottom = h.y - 2 - Int(u * 22)                             // rises 22 rows
            let a = CGFloat(u < 0.12 ? u / 0.12 : (u > 0.7 ? (1 - u) / 0.3 : 1))
            let col = PALETTE["e"]!.withAlphaComponent(a)
            for (r, row) in glyph.enumerated() {
                for (c, ch) in row.enumerated() where ch != "." {
                    // never mirrored (a backwards Z is an S): place the glyph by its mirrored anchor instead
                    let ax = mirrored ? cellW - 1 - (x + n - 1) + c : x + c
                    px(ax, CHUTE_ROWS + bottom - n + 1 + r, col)
                }
            }
        }
    }

    func drawArt(_ rows: [String], ox: Int? = nil, topRow: Int, yOffset: ((Int) -> Int)? = nil) {
        let ox = ox ?? (cellW - rows[0].count) / 2
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() { if let c = PALETTE[ch] { px(ox + x, topRow + y + (yOffset?(x) ?? 0), c) } }
        }
    }

    func drawChute() {
        // From the reference recording: a packed bundle pops up high on long strings, opens through half size and
        // snaps to the full dome (with a touch of overshoot), ~0.3 s. Resampled every frame from CHUTE.
        // The canopy also swings over him like a pendulum: shifted sideways and tilted, strings follow.
        let o = max(0, min(1.08, chuteOpen))
        let fullW = CHUTE[0].count, fullH = CHUTE.count
        let w = max(4, Int((4 + CGFloat(fullW - 4) * o).rounded())), hgt = max(2, Int((2 + CGFloat(fullH - 2) * min(1, o)).rounded()))
        let art = canopy(w, hgt)
        // full dome: hem 9 rows above his raised hands (as in the recording); the packed bundle starts higher
        let handsRow = CHUTE_ROWS + 15
        let top = handsRow - 9 - hgt - Int(((1 - min(1, o)) * 4).rounded())
        let ox = (cellW - w) / 2 + chuteShift
        let tilt: (Int) -> Int = { x in Int((CGFloat(self.chuteTilt) * (CGFloat(x) - CGFloat(w) / 2) / (CGFloat(w) / 2)).rounded()) }
        drawArt(art, ox: ox, topRow: top, yOffset: tilt)
        // two strings to each hand: an outer one from the hem's corner, an inner one hanging nearly straight
        let inner = max(1, w * 9 / 32), hem = top + hgt
        let lh = 8, rh = 33      // the hands (cheer_up pose: symmetric, so the same when he faces left)
        string(ox + 1, hem + tilt(1), lh, handsRow)
        string(ox + inner, hem + tilt(inner), lh + 2, handsRow)
        string(ox + w - 1 - inner, hem + tilt(w - 1 - inner), rh, handsRow)
        string(ox + w - 2, hem + tilt(w - 2), rh + 2, handsRow)
    }

    func drawLaptop() {
        var art = LAPTOP[min(laptop, LAPTOP.count - 1)]
        if laptop == 2 {      // a key or two lit as he types
            var last = Array(art[art.count - 1])
            for i in 3..<last.count where (i + keys) % 2 == 0 { last[i] = "G" }
            art[art.count - 1] = String(last)
        }
        let onRight = !mirrored                      // in front of him: unmirrored art faces right
        if onRight { art = art.map { String($0.reversed()) } }
        let ox = onRight ? cellW - 11 : 11 - art[0].count
        drawArt(art, ox: ox, topRow: CHUTE_ROWS + cellH - art.count)
    }

    func string(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
        let c = rgb(0x9C9AA0)
        var x = x0, y = y0
        let dx = abs(x1 - x0), sx = x0 < x1 ? 1 : -1, dy = -abs(y1 - y0), sy = y0 < y1 ? 1 : -1
        var err = dx + dy
        while true {
            px(x, y, c)
            if x == x1 && y == y1 { break }
            let e2 = 2 * err
            if e2 >= dy { err += dy; x += sx }
            if e2 <= dx { err += dx; y += sy }
        }
    }

    // the canopy art resampled to w x h (nearest); fringe = keep the string-loop bottom row
    func canopy(_ w: Int, _ h: Int, fringe: Bool = true) -> [String] {
        let fullW = CHUTE[0].count, fullH = CHUTE.count
        return (0..<h).map { y in
            let sy = y == h - 1 ? fullH - 1 : min(fullH - 2, y * (fullH - 1) / max(1, h - 1))
            let src = Array(CHUTE[sy])
            return String((0..<w).map { x in src[min(fullW - 1, x * fullW / w)] })
        }
    }

    // Parachute touchdown, timed frame by frame from the reference recording (t = seconds since touchdown):
    // 0-0.16 the strings let go and the canopy floats on its own, flattening and sinking onto him;
    // 0.16-0.35 it lies draped over his head (a little lopsided, one eye peeking out);
    // 0.35-0.5 he has popped out and it lies flat on the ground behind him; 0.5-0.67 it spreads
    // longer and flatter; then it's gone.
    func drawChuteLanding(over: Bool) {
        let t = chuteLand
        let behind = mirrored ? 1 : -1                         // facing right (unmirrored) → behind is left
        func put(_ art: [String], _ ox: Int, _ top: Int) {
            for (y, row) in art.enumerated() { for (x, ch) in row.enumerated() { if let c = PALETTE[ch] { px(ox + x, top + y, c) } } }
        }
        if t < 0.16 {
            guard over else { return }
            let k = t / 0.16, e = k * k                       // hangs, then drops onto him
            let w = Int((32 - 4 * k).rounded()), h = Int((11 - 4 * k).rounded())
            let top0 = CGFloat(CHUTE_ROWS + 15 - 9 - 11), top1 = CGFloat(CHUTE_ROWS + 13)
            let top = Int((top0 + (top1 - top0) * e).rounded())
            put(canopy(w, h, fringe: false), (cellW - w) / 2, top)
        } else if t < 0.35 {
            guard over else { return }
            let w = 20
            put(canopy(w, 7), (cellW - w) / 2 + behind * 3, CHUTE_ROWS + 13)
        } else if t < 0.67 {
            guard !over else { return }
            let long = t >= 0.5
            let w = long ? 26 : 15, h = long ? 2 : 4
            let near = behind < 0 ? 28 : cellW - 28           // starts under him, lies out behind him
            let ox = behind < 0 ? near - w : near
            put(canopy(w, h, fringe: false), ox, CHUTE_ROWS + 34 - h)
        }
    }

    // cell-space pixel (row 0 = top of the 44x34 cell), mirrored with him
    func cpx(_ x: Int, _ r: Int, _ c: NSColor) { px(mirrored ? cellW - 1 - x : x, CHUTE_ROWS + r, c) }

    // The glide suit, as in the Claude app: front view, goggles on, legs splayed, arms become striped
    // wings that unfold (wingOut) and bank: the trailing wing tips up steeply, the leading one levels.
    func drawSuit() {
        for (i, row) in GLIDE_BODY.enumerated() {
            for (x, ch) in row.enumerated() { if let c = PALETTE[ch] { cpx(x, GLIDE_TOP + i, c) } }
        }
        let L = min(13, Int((13 * wingOut).rounded()))
        guard L > 0 else { return }
        let o = PALETTE["o"]!, d = PALETTE["d"]!, cream = PALETTE["c"]!
        for side in [-1, 1] {                                  // -1: wing on the art's left, +1: right
            // bank > 0: descending. Which wing trails depends on the way he faces.
            let trailing = (side == 1) == mirrored             // facing right (unmirrored) → left wing trails
            let b = CGFloat(abs(bank))
            let slope = max(-0.05, 0.42 + (trailing ? 0.26 : -0.22) * b)
            for dd in 1...L {
                let x = side == 1 ? 30 + dd : 13 - dd
                let rise = Int((CGFloat(dd) * slope).rounded())
                let th = max(3, 8 - dd / 4)
                let top = 17 - rise
                let stripe = dd % 5 == 3 || dd % 5 == 4
                var bottom = top + th - 1
                if stripe { bottom += 1 }                      // jagged trailing edge under each stripe
                if dd == L { bottom = top + 1 }                // pointed tip
                for r in top...bottom {
                    let c = r == top ? d : (stripe ? cream : o)
                    cpx(mirrored ? cellW - 1 - x : x, r, c)     // cpx mirrors; keep the art's own side
                }
            }
        }
    }

    // goggles pushed up on his forehead (the arms-up "cheer_up" pose, eyes at rows 21-22)
    func drawGogglesUp() {
        let rim = PALETTE["g"]!, lens = rgb(0xD9D6DD)
        for lx in [14, 24] {
            for x in lx...(lx + 5) { cpx(x, 18, rim); cpx(x, 20, rim) }
            cpx(lx, 19, rim); cpx(lx + 5, 19, rim)
            for x in (lx + 1)...(lx + 4) { cpx(x, 19, lens) }
        }
        for x in 20...23 { cpx(x, 19, rim) }
    }

    // Rockets, from the reference recording at 6x: his normal pose (eyes open, arms out) gripping a grey tube at
    // each arm tip, right against his head: 3 wide, rows 18-28. Flames out the bottom: as long as the
    // thrust (8-9 at takeoff, 5-6 cruising, 2-3 stubs as he arrives), flickering, bending with motion.
    func drawRockets() {
        let flick = [0, 1, 0, -1][thrustPhase % 4]
        let len = max(2, Int(flameLen.rounded()) + flick)
        for tx in [11, 30] {
            for r in 18...28 {
                let cap = r == 18 || r == 28
                cpx(tx, r, PALETTE[cap ? "N" : "T"]!); cpx(tx + 1, r, PALETTE[cap ? "N" : "R"]!); cpx(tx + 2, r, PALETTE["N"]!)
            }
            let wob = sin(CGFloat(CACurrentMediaTime()) * 23 + CGFloat(tx)) * 0.6
            for i in 0..<len {
                let r = 29 + i
                let bend = (flameLean * 0.55 + wob * 0.25) * CGFloat(i)
                let x = tx + Int((mirrored ? -bend : bend).rounded())
                if i < len - 2 {
                    cpx(x, r, PALETTE["f"]!); cpx(x + 1, r, PALETTE["y"]!); cpx(x + 2, r, PALETTE["f"]!.withAlphaComponent(0.85))
                } else {
                    cpx(x + 1, r, (i == len - 1 ? PALETTE["f"]! : PALETTE["y"]!))
                }
            }
        }
    }

    func line(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
        var x = x0, y = y0
        let dx = abs(x1 - x0), sx = x0 < x1 ? 1 : -1, dy = -abs(y1 - y0), sy = y0 < y1 ? 1 : -1
        var err = dx + dy
        while true {
            px(x, y, PALETTE["s"]!)
            if x == x1 && y == y1 { break }
            let e2 = 2 * err
            if e2 >= dy { err += dy; x += sx }
            if e2 <= dx { err += dx; y += sy }
        }
    }

    // mouse: only reaches us while the pointer is on Clawd's own pixels (see Buddy.hover)
    override func mouseDown(with e: NSEvent) { buddy?.grab() }
    override func mouseDragged(with e: NSEvent) { buddy?.drag() }
    override func mouseUp(with e: NSEvent) { buddy?.release() }
    override func rightMouseDown(with e: NSEvent) { buddy?.react() }
}

// The fading dotted trail behind him while he flies. Its own small click-through window that
// travels with him, only on screen during a throw.
final class TrailView: NSView {
    var dots: [(CGPoint, Double)] = []     // CG screen points + time
    var puffs: [(CGPoint, Double, CGVector)] = []   // rocket smoke and landing dust: where, when, drift (pt/s)
    var origin = CGPoint.zero              // CG top-left of this window
    override var isFlipped: Bool { true }
    override func draw(_ r: NSRect) {
        let now = CACurrentMediaTime()
        for (i, d) in dots.enumerated() where i % 3 != 2 {     // dashes: two dots, a gap
            let a = max(0, 1 - (now - d.1) / 0.5)
            if a <= 0 { continue }
            PALETTE["c"]!.withAlphaComponent(CGFloat(a) * 0.85).setFill()
            let x = ((d.0.x - origin.x) / PIXEL).rounded() * PIXEL, y = ((d.0.y - origin.y) / PIXEL).rounded() * PIXEL
            NSRect(x: x, y: y, width: PIXEL, height: PIXEL).fill()
        }
        for p in puffs {                       // little grey squares, like the Claude app's: 2 art px, then 1
            let age = now - p.1, a = max(0, 1 - age / 0.6)
            if a <= 0 { continue }
            let at = CGPoint(x: p.0.x + p.2.dx * CGFloat(age), y: p.0.y + p.2.dy * CGFloat(age))
            let sz = age > 0.35 ? PIXEL : PIXEL * 2
            PALETTE["m"]!.withAlphaComponent(CGFloat(a) * 0.9).setFill()
            let x = ((at.x - origin.x) / PIXEL).rounded() * PIXEL, y = ((at.y - origin.y) / PIXEL).rounded() * PIXEL
            NSRect(x: x - sz / 2, y: y, width: sz, height: sz).fill()
        }
    }
}

enum Motion {
    case none
    case walk(to: CGFloat, speed: CGFloat)
    case hop(from: CGPoint, to: CGPoint, start: Double, dur: Double)
    case chute(from: CGPoint, to: CGPoint, start: Double, dur: Double)   // drifts to the spot, swaying
    case fling(v: CGVector, start: Double)                              // just thrown: drag bleeds speed off
    case glide(from: CGPoint, ctrl: CGPoint, to: CGPoint, start: Double, dur: Double)
    case drop(v: CGVector, floor: Perch, home: Perch?)                  // thrown down: gravity, then jetpack home
    case jet(v: CGVector, to: CGPoint)                                  // jetpack: a damped spring to the spot
    case held
}

final class Buddy: NSObject {
    let atlas: Atlas
    let window: BuddyPanel
    let view = BuddyView()
    let trailWin: BuddyPanel
    let trail = TrailView()
    var pos = CGPoint(x: -500, y: -500)     // feet, CG (top-left) coords — the physics state
    var prevPos = CGPoint(x: -500, y: -500) // previous physics step (for interpolation)
    var perch: Perch?
    var targetPerch: Perch?                  // where the current flight will land
    var homePerch: Perch?                    // where he was picked up from
    var floorCheck: Double = 0
    var suitStart: Double = 0
    var tumbleStart: Double = 0, rescueTried = false
    var fastFollow: Timer?, lastWinMove: Double = 0, lastPuff: Double = 0
    var tumbling = false                     // thrown hard (or unlucky): no glider, he crashes and gets dizzy
    var manualPerch = false                  // he was put here by hand: stay until the next app switch
    var motion = Motion.none
    var anim = "idle", animStart = Date(), animUntil: Date? = nil, animThen = "idle", animThenFor: Double? = nil
    var cellIndex = 0
    var facingLeft = false
    var hidden = false, hiddenUntil: Date?
    var ticker: Timer?, tickerHz: Double = 0
    var link: CADisplayLink?
    var lastFrame: Double = 0, accumulator: Double = 0
    var frameCount = 0, frameMaxGap = 0.0          // test stats
    var idleTimer: Timer?
    var statusItem: NSStatusItem?
    var elementCache: (win: Int, at: Date, perch: Perch?)? = nil
    var axBusy = false
    var lastAXState: Bool?
    // pointer / dragging
    var catching = false                     // window currently takes mouse events
    var dragging = false, dragMoved: CGFloat = 0, grabOffset = CGVector.zero, grabAt = Date()
    var samples: [(CGPoint, Double)] = []
    var lingerSince: Date?
    var lookingAtPointer = false
    // little scripted bits (the click → laptop routine)
    var routine = 0                          // token; 0 = none running
    var routineStart = 0.0, routineTook = 0.0
    // moods
    var busy = false, busyAnim = "think", busySince = Date(), lastBusySeen = Date.distantPast
    var asleep = false

    init(spritesDir: String) {
        atlas = Atlas(dir: spritesDir)
        let w = CGFloat(atlas.cellW) * PIXEL, h = CGFloat(CHUTE_ROWS + atlas.cellH + FOOT_ROWS) * PIXEL
        window = BuddyPanel(contentRect: NSRect(x: 0, y: 0, width: w, height: h),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        trailWin = BuddyPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 800),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        for win in [window, trailWin] {
            win.isOpaque = false
            win.backgroundColor = .clear
            win.hasShadow = false
            win.ignoresMouseEvents = true                       // click-through (Buddy: except on Clawd, see hover())
            win.becomesKeyOnlyIfNeeded = true
            win.hidesOnDeactivate = false
            win.level = .statusBar                              // above app windows, below menus
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            win.isReleasedWhenClosed = false
            if HIDE_FROM_CAPTURE { win.sharingType = .none }    // never in screen shares or recordings
        }
        window.acceptsMouseMovedEvents = true
        view.frame = NSRect(x: 0, y: 0, width: w, height: h)
        view.cellW = atlas.cellW; view.cellH = atlas.cellH; view.hands = atlas.hands; view.buddy = self
        window.contentView = view
        trail.frame = NSRect(x: 0, y: 0, width: 800, height: 800)
        trailWin.contentView = trail
        setAnim("idle")

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(appChanged), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        ws.addObserver(self, selector: #selector(appChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // pointer: event-driven (global mouse-moved needs no permission), plus our own events while catching
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] e in
            self?.hover()
            if e.type == .leftMouseDragged { self?.kickFollow() }     // maybe dragging his window: ride it smoothly
        }
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] e in self?.hover(); return e }
        // slow polls: ride the perch window (4 Hz, one-window query), re-check the front window (0.5 Hz),
        // and Claude's busy signals + sleepiness (every 3 s)
        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.follow() }
        Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in self?.refreshPerch() }
        Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in self?.checkMoods() }
        // the display link drives motion at the display's refresh; paused whenever he isn't moving
        let l = view.displayLink(target: self, selector: #selector(frame(_:)))
        l.add(to: .main, forMode: .common)
        l.isPaused = true
        link = l
        makeMenu()
        registerHotkey()
        writeStatus()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.refreshPerch() }
        scheduleIdle()
        startDebugFifo()
    }

    // ---------- sprite ----------
    var moving: Bool { if case .none = motion { return false }; return true }
    var free: Bool { !moving && !dragging && routine == 0 }

    func setAnim(_ name: String, for dur: Double? = nil, then: String = "idle", thenFor: Double? = nil) {
        let n = atlas.anims[name] != nil ? name : "idle"
        if anim != n { anim = n; animStart = Date() }
        if let d = dur { animUntil = Date().addingTimeInterval(d) }
        else if let a = atlas.anims[n], !a.loop, a.cells.count > 1 {     // one-shot: play once, then `then`
            animUntil = Date().addingTimeInterval(length(n))
        } else { animUntil = nil }
        animThen = then; animThenFor = thenFor
        render()
        updateTicker()
    }

    func length(_ name: String) -> Double {
        guard let a = atlas.anims[name] else { return 1 }
        return Double(a.cells.count * max(a.ms, 60)) / 1000
    }

    func render() {
        guard let a = atlas.anims[anim], !a.cells.isEmpty else { return }
        var i = 0
        if a.ms > 0 && a.cells.count > 1 {
            let k = Int(Date().timeIntervalSince(animStart) * 1000) / a.ms
            i = a.loop ? k % a.cells.count : min(k, a.cells.count - 1)
        }
        cellIndex = a.cells[i]
        if anim == "hunch" {
            if view.laptop != 2 || view.keys != i { view.laptop = 2; view.keys = i; view.needsDisplay = true }
        } else if routine == 0 && view.laptop >= 0 { view.laptop = -1; view.needsDisplay = true }
        if anim == "sleep" {           // the Zs move every tick
            if view.sleepStart < 0 { view.sleepStart = CACurrentMediaTime() }
            view.head = atlas.top(cell: cellIndex); view.needsDisplay = true
        } else if view.sleepStart >= 0 { view.sleepStart = -1; view.needsDisplay = true }
        let c = atlas.cell(cellIndex)
        if c !== view.cell || view.mirrored != facingLeft { view.cell = c; view.mirrored = facingLeft; view.needsDisplay = true }
    }

    func spriteTick() {
        if let u = animUntil, Date() >= u {
            animUntil = nil; let next = animThen, nf = animThenFor; animThen = "idle"; animThenFor = nil
            setAnim(next, for: nf, then: restAnim())
        }
        render()
    }

    // Window position: interpolated physics position, snapped to device pixels (never to art pixels).
    func place(_ p: CGPoint? = nil) {
        let p = p ?? pos
        let s = window.backingScaleFactor > 0 ? window.backingScaleFactor : 2
        let f = window.frame
        let x = ((p.x - f.width / 2) * s).rounded() / s
        let y = ((primaryHeight() - p.y - CGFloat(FOOT_ROWS) * PIXEL) * s).rounded() / s
        if abs(f.minX - x) > 0.01 || abs(f.minY - y) > 0.01 { window.setFrameOrigin(NSPoint(x: x, y: y)) }
    }

    // Sprite-only animation runs on a cheap timer at the animation's own frame rate; motion uses the
    // display link. Neither runs while he just stands there.
    func updateTicker() {
        link?.isPaused = !(moving && !hidden)
        var hz = 0.0
        if !moving {
            if let a = atlas.anims[anim], a.cells.count > 1, a.ms > 0 { hz = min(30, 1000.0 / Double(a.ms)) }
            if hz == 0, animUntil != nil { hz = 10 }
            if anim == "sleep" { hz = 12 }         // floating Zs: smooth enough, still cheap
        }
        if hidden { hz = 0 }
        if hz == tickerHz { return }
        ticker?.invalidate(); ticker = nil; tickerHz = hz
        if hz > 0 { ticker = Timer.scheduledTimer(withTimeInterval: 1 / hz, repeats: true) { [weak self] _ in self?.spriteTick() } }
    }

    func startMotion(_ m: Motion) {
        if view.squash != 0 || view.gogglesUp { view.squash = 0; view.gogglesUp = false; view.needsDisplay = true }
        let wasMoving = moving
        motion = m
        if !wasMoving { lastFrame = CACurrentMediaTime(); accumulator = 0; prevPos = pos; frameCount = 0; frameMaxGap = 0 }
        updateTicker()
    }

    func stopMotion() {
        motion = .none
        prevPos = pos
        updateTicker()
    }

    // ---------- per display frame ----------
    @objc func frame(_ l: CADisplayLink) {
        let now = CACurrentMediaTime()
        if moving { frameCount += 1; frameMaxGap = max(frameMaxGap, now - lastFrame) }
        accumulator += min(0.1, max(0, now - lastFrame))
        lastFrame = now
        while accumulator >= STEP && moving {
            prevPos = pos
            step(STEP, now: now - accumulator)
            accumulator -= STEP
        }
        if moving {
            let a = CGFloat(accumulator / STEP)
            place(CGPoint(x: prevPos.x + (pos.x - prevPos.x) * a, y: prevPos.y + (pos.y - prevPos.y) * a))
        } else { place() }
        if view.thrust, Int(now * 20) % 4 != view.thrustPhase { view.thrustPhase = Int(now * 20) % 4; view.needsDisplay = true }
        updateTrail(now)
        spriteTick()
    }

    func step(_ dt: Double, now t: Double) {
        let h = CGFloat(dt)
        switch motion {
        case .none, .held: break
        case .walk(let tx, let speed):
            let d = speed * h
            if abs(tx - pos.x) <= d { pos.x = tx; stopMotion(); if let tp = targetPerch { perch = tp; targetPerch = nil }; setAnim(restAnim()) }
            else { pos.x += tx > pos.x ? d : -d }
        case .hop(let a, let b, let start, let dur):
            let u = CGFloat(min(1, (t - start) / dur)), e = u * u * (3 - 2 * u)
            let arc = 18 + hypot(b.x - a.x, b.y - a.y) * 0.12
            pos = CGPoint(x: a.x + (b.x - a.x) * e, y: a.y + (b.y - a.y) * u - arc * 4 * u * (1 - u))
            if u >= 1 { pos = b; land(soft: true) }
        case .chute(let a, let b, let start, let dur):
            // drifts over to the spot (eased), descends steadily, and swings like a pendulum that settles
            let u = CGFloat(min(1, (t - start) / dur)), e = u * u * (3 - 2 * u)
            let drift = b.x - a.x, age = CGFloat(t - start)
            // open: ease-out with a small overshoot (back), 0.3 s
            let k = min(1, age / 0.3), c1: CGFloat = 1.4
            let open = k >= 1 ? 1 : 1 + (c1 + 1) * pow(k - 1, 3) + c1 * pow(k - 1, 2)
            if abs(open - view.chuteOpen) > 0.01 { view.chuteOpen = open; view.needsDisplay = true }
            let amp = min(13, 6 + abs(drift) * 0.035) * (1 - pow(u, 3))
            let sway = amp * sin(age * 2 * .pi / 1.4)
            pos = CGPoint(x: a.x + drift * e + sway, y: a.y + (b.y - a.y) * u)
            if abs(drift) > 20 { facingLeft = drift < 0 }
            // canopy lags the swing and leans into the drift
            let lead = drift == 0 ? 0 : (drift > 0 ? 1 : -1) * 3 * (1 - e)
            let shift = Int(((-sway * 0.45 / PIXEL) + lead).rounded())
            let tilt = max(-2, min(2, Int((sway / 5 + lead / 2).rounded())))
            if shift != view.chuteShift || tilt != view.chuteTilt { view.chuteShift = shift; view.chuteTilt = tilt; view.needsDisplay = true }
            if u >= 1 { pos = b; landFromChute() }
        case .fling(var v, let start):
            let k = exp(-h / FLING_TAU)
            v.dx *= k; v.dy = v.dy * k + 260 * h      // a touch of gravity so the arc sags
            pos.x += v.dx * h; pos.y += v.dy * h
            bounce(&v)
            if t - start > 0.15 && !view.glider { view.glider = true; view.wingOut = 0; suitStart = t; setAnim("fall"); view.needsDisplay = true }
            if view.glider && view.wingOut < 1 { let k = CGFloat(min(1, (t - suitStart) / 0.16)); view.wingOut = 1 - pow(1 - k, 3); view.needsDisplay = true }
            facingLeft = v.dx < 0
            if hypot(v.dx, v.dy) < 140 { rescue() } else { motion = .fling(v: v, start: start) }
        case .glide(let a, let c, let b, let start, let dur):
            let u = min(1, (t - start) / dur)
            let s = CGFloat(u * u * (3 - 2 * u))
            let p = bez(a, c, b, s)
            let d = CGPoint(x: 2 * (1 - s) * (c.x - a.x) + 2 * s * (b.x - c.x), y: 2 * (1 - s) * (c.y - a.y) + 2 * s * (b.y - c.y))
            pos = p
            if abs(d.x) > 1 { facingLeft = d.x < 0 }
            let ang = atan2(d.y, max(1, abs(d.x))) * 180 / .pi    // + = descending
            let bank = max(-2, min(2, Int((ang / 16).rounded())))
            if bank != view.bank { view.bank = bank; view.needsDisplay = true }
            // the wings fold in over the last bit, just before touchdown
            if u >= 1 { pos = b; landFromGlide() }
        case .drop(var v, var floor, let home):
            v.dy += GRAVITY * h; v.dx *= exp(-h / 0.5)
            pos.x += v.dx * h; pos.y += v.dy * h
            bounce(&v)
            // keep looking for the window actually under him, so a tumble still lands on it
            if t - floorCheck > 0.04 && pos.y < floor.y - 2 { floorCheck = t; floor = perchBelow(x: pos.x, y: pos.y) }
            // in the air long enough with a long way to fall: sometimes he catches himself
            if tumbling && !rescueTried && t - tumbleStart > 0.45 {
                rescueTried = true
                if floor.y - pos.y > 200 && Double.random(in: 0..<1) < 0.6 {
                    tumbling = false; facingLeft = v.dx < 0
                    rescue(); return
                }
            }
            if pos.y >= floor.y {
                pos.y = floor.y; pos.x = min(max(pos.x, floor.minX), floor.maxX)
                let hard = tumbling || v.dy > 900
                tumbling = false
                stopMotion(); view.glider = false
                if hard { setAnim("crouch", for: 0.2, then: "dizzy", thenFor: 1.8) }
                else { setAnim("crouch", for: 0.35, then: "idle") }
                if hard { perch = floor; manualPerch = true }
                else if let hp = home, hp.y < floor.y - 30 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { if self.free { self.jet(to: hp) } }
                } else { perch = floor; manualPerch = true }
            } else { motion = .drop(v: v, floor: floor, home: home) }
        case .jet(var v, let to):
            // a slightly under-damped spring: slow, controlled, a small overshoot, then settles
            let w: CGFloat = 4.6, z: CGFloat = 0.7
            v.dx += (w * w * (to.x - pos.x) - 2 * z * w * v.dx) * h
            v.dy += (w * w * (to.y - pos.y) - 2 * z * w * v.dy) * h
            view.flameLean = max(-1.2, min(1.2, -v.dx / 350))
            let left = hypot(to.x - pos.x, to.y - pos.y), sp = hypot(v.dx, v.dy)
            let want = left < 30 ? 2.5 : min(9, 4 + sp / 140)
            view.flameLen += (want - view.flameLen) * min(1, h * 12)
            pos.x += v.dx * h; pos.y += v.dy * h
            if hypot(to.x - pos.x, to.y - pos.y) < 0.6 && hypot(v.dx, v.dy) < 12 { pos = to; land(soft: true) }
            else { motion = .jet(v: v, to: to) }
        }
    }

    func bez(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ s: CGFloat) -> CGPoint {
        CGPoint(x: (1 - s) * (1 - s) * a.x + 2 * (1 - s) * s * c.x + s * s * b.x,
                y: (1 - s) * (1 - s) * a.y + 2 * (1 - s) * s * c.y + s * s * b.y)
    }

    func bounce(_ v: inout CGVector) {
        let s = screenAt(CGPoint(x: pos.x, y: max(pos.y, 1))) ?? NSScreen.main!
        let f = cgFrame(s)
        if pos.x - BODY_W / 2 < f.minX { pos.x = f.minX + BODY_W / 2; v.dx = abs(v.dx) * 0.6 }
        if pos.x + BODY_W / 2 > f.maxX { pos.x = f.maxX - BODY_W / 2; v.dx = -abs(v.dx) * 0.6 }
        if pos.y - BODY_H - 30 < f.minY { pos.y = f.minY + BODY_H + 30; v.dy = abs(v.dy) * 0.6 }
        if pos.y > f.maxY { pos.y = f.maxY; v.dy = -abs(v.dy) * 0.5 }
    }

    func landFromChute() {
        stopMotion()
        view.chute = false; view.glider = false; view.thrust = false; view.bank = 0; view.chuteShift = 0; view.chuteTilt = 0
        if let t = targetPerch { perch = t; targetPerch = nil }
        let t0 = CACurrentMediaTime()
        func dust(_ at: Double) {
            for (dx, k) in [(-1.0, 0), (-1.0, 1), (1.0, 0), (1.0, 1)] as [(CGFloat, Int)] {
                trail.puffs.append((CGPoint(x: pos.x + dx * CGFloat(16 + 5 * k), y: pos.y - 3), at + Double(k) * 0.03,
                                    CGVector(dx: dx * CGFloat(45 + 30 * k), dy: -6)))
            }
        }
        dust(t0)
        view.chuteLand = 0
        setAnim("crouch", for: 30)
        var stage = 0
        let tick = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] tm in
            guard let self = self else { tm.invalidate(); return }
            let t = CACurrentMediaTime() - t0
            if self.moving || self.dragging || t >= 0.67 {
                self.view.chuteLand = -1; self.view.needsDisplay = true; tm.invalidate()
                if !self.moving && !self.dragging { self.setAnim("cheer_up", for: 0.3, then: self.restAnim()) }
                return
            }
            if stage == 0 && t >= 0.16 { stage = 1; self.setAnim("idle", for: 30); dust(CACurrentMediaTime()) }
            if stage == 1 && t >= 0.35 { stage = 2; self.setAnim("cheer_up", for: 30) }
            self.view.chuteLand = CGFloat(t); self.view.needsDisplay = true
            self.updateTrail(CACurrentMediaTime())
        }
        RunLoop.main.add(tick, forMode: .common)
        updateTrail(t0)
    }

    // the canopy collapses back into a bundle and drops onto him (~0.2 s) instead of vanishing
    func foldChute() {
        let t0 = CACurrentMediaTime()
        let ghost = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            let k = CGFloat((CACurrentMediaTime() - t0) / 0.2)
            if k >= 1 || self.moving || self.dragging { self.view.chute = false; self.view.chuteOpen = 1; self.view.needsDisplay = true; t.invalidate(); return }
            self.view.chute = true; self.view.chuteOpen = 1 - k * k; self.view.needsDisplay = true
        }
        RunLoop.main.add(ghost, forMode: .common)
    }

    // From the reference recording: squash with a puff of dust, then arms up with the goggles pushed onto his
    // forehead and eyes squeezed shut, then himself again, goggles gone.
    func landFromGlide() {
        // From the reference recording, frame by frame (t = seconds since touchdown): the wings stay spread right
        // to the ground; 0-0.16 a wide squash (wingtips folded at the corners, goggles already off his
        // eyes, grey dust at the feet); 0.16-0.32 a narrower squash while the dust squares slide out;
        // 0.32-0.61 arms up, eyes squeezed shut, goggles on top of his head; then himself, goggles gone.
        stopMotion()
        view.chute = false; view.glider = false; view.thrust = false; view.bank = 0; view.wingOut = 1
        if let t = targetPerch { perch = t; targetPerch = nil }
        view.squash = 1; view.needsDisplay = true
        setAnim("crouch", for: 5)                            // the squash sprites draw over it; we switch by hand
        let go = DispatchTime.now()
        DispatchQueue.main.asyncAfter(deadline: go + 0.16) {
            guard self.view.squash == 1 else { return }
            self.view.squash = 2; self.view.needsDisplay = true
            let now = CACurrentMediaTime()
            for (dx, k) in [(-1.0, 0), (-1.0, 1), (1.0, 0), (1.0, 1)] as [(CGFloat, Int)] {
                self.trail.puffs.append((CGPoint(x: self.pos.x + dx * CGFloat(20 + 6 * k), y: self.pos.y - 3), now,
                                         CGVector(dx: dx * CGFloat(40 + 25 * k), dy: 0)))
            }
            self.updateTrail(now); self.endTrail()
        }
        DispatchQueue.main.asyncAfter(deadline: go + 0.32) {
            guard self.view.squash != 0, !self.moving, !self.dragging else { return }   // picked up meanwhile
            self.view.squash = 0
            self.setAnim("cheer_up", for: 5)
            self.view.gogglesUp = true; self.view.needsDisplay = true
        }
        DispatchQueue.main.asyncAfter(deadline: go + 0.61) {
            guard self.view.gogglesUp, !self.moving, !self.dragging else { return }
            self.view.gogglesUp = false; self.view.needsDisplay = true
            self.setAnim(self.restAnim())
        }
    }

    func restAnim() -> String { busy ? busyAnim : (asleep ? "sleep" : "idle") }

    func land(soft: Bool) {
        stopMotion()
        view.chute = false; view.glider = false; view.thrust = false; view.bank = 0; view.needsDisplay = true
        if let t = targetPerch { perch = t; targetPerch = nil }
        endTrail()
        // a soft landing squash, then (now and then) a little pleased gesture
        let r = ["idle", "idle", "wave", "thumbs_up"].randomElement()!
        setAnim("crouch", for: 0.16, then: r, thenFor: r == "idle" ? nil : min(length(r), 1.4))
    }

    // ---------- where to stand ----------
    @objc func appChanged() {
        manualPerch = false
        if asleep { wakeUp() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.refreshPerch() }
    }
    @objc func screensChanged() { manualPerch = false; refreshPerch() }

    func refreshPerch() {
        if let u = hiddenUntil, Date() >= u { setHidden(false) }
        writeStatus()
        rescueIfOffScreen()
        if hidden || dragging || moving || routine != 0 { return }
        if manualPerch, let p = perch, p.windowID == 0 || windowRect(p.windowID) != nil { return }
        manualPerch = false
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() { return }
        var p: Perch
        if let w = frontWindow() {
            let s = screenAt(CGPoint(x: w.rect.midX, y: w.rect.midY))
            p = (isFullScreen(w.rect) ? nil : windowPerch(w).flatMap { onScreenPart($0, s) }) ?? cornerPerch(on: s)
            // with Accessibility: the top edge of the box he types in, inside the window
            if let c = elementCache, c.win == w.id, var ep = c.perch {
                ep.windowID = w.id; p = ep
            }
            lookForElementPerch(w)
        } else {
            p = cornerPerch(on: NSScreen.main)
        }
        travel(to: p)
    }

    // 18 Dec: his display link only ticks while his window is on a display. A move that carried him off
    // every screen (riding a window that slid away) froze there for good, and refreshPerch, which waits
    // for moves to finish, never ran again: he was gone until a restart. If he's off every screen,
    // drop whatever he was doing so refreshPerch brings him back in from the edge.
    func onAnyScreen() -> Bool {
        let f = window.frame
        return NSScreen.screens.contains(where: { $0.frame.intersects(f) })
    }

    func rescueIfOffScreen() {
        if hidden || dragging || perch == nil || onAnyScreen() { return }
        if ProcessInfo.processInfo.environment["BUDDY_DEBUG_FIFO"] != nil { return }   // Record works off screen
        cancelRoutine()
        stopMotion()
        view.chute = false; view.glider = false; view.thrust = false; view.bank = 0; view.needsDisplay = true
        targetPerch = nil; perch = nil; manualPerch = false
        pos = CGPoint(x: -500, y: -500); prevPos = pos       // "nowhere": travel() enters from the edge
    }

    // Only the part of a window's top edge that's over its screen: a window hanging off the side
    // shouldn't send him off it. Nil when none of it is.
    func onScreenPart(_ p: Perch, _ s: NSScreen?) -> Perch? {
        guard let s = s else { return p }
        let f = cgFrame(s)
        var q = p
        q.minX = max(p.minX, f.minX + BODY_W / 2 + 6); q.maxX = min(p.maxX, f.maxX - BODY_W / 2 - 6)
        return q.minX <= q.maxX ? q : nil
    }

    func lookForElementPerch(_ w: Win) {
        guard hasAX(), !axBusy else { return }
        if let c = elementCache, c.win == w.id, Date().timeIntervalSince(c.at) < 6 { return }
        axBusy = true
        DispatchQueue.global(qos: .utility).async {
            let ep = elementPerch(pid: w.pid, in: w.rect)
            DispatchQueue.main.async {
                self.axBusy = false
                let changed = ep?.y != self.elementCache?.perch?.y
                self.elementCache = (w.id, Date(), ep)
                if changed { self.refreshPerch() }
            }
        }
    }

    func travel(to p: Perch) {
        let samePlace = perch.map { $0.kind == p.kind && $0.windowID == p.windowID && abs($0.y - p.y) < 1 } ?? false
        let firstTime = perch == nil || pos.x < -400
        perch = p
        if samePlace {
            let cx = min(max(pos.x, p.minX), p.maxX)
            if abs(cx - pos.x) > 0.5, free { walk(to: cx, speed: WALK_SPEED) }
            return
        }
        let span = p.maxX - p.minX
        let tx = p.maxX - CGFloat.random(in: 0...min(p.kind == "element" ? 20 : 70, span))   // near the right end
        let to = CGPoint(x: tx, y: p.y)
        let d = hypot(to.x - pos.x, to.y - pos.y)
        let sameScreen = screenAt(pos) == screenAt(to)
        // 18 Dec, his call: never teleport. He travels from where he is; only when there is no "where he
        // is" on that screen (first start, another display) does he come in from the edge of the screen.
        if asleep { wakeUp() }
        if firstTime || !sameScreen { enter(to: to, perch: p); return }
        targetPerch = p
        let dx = to.x - pos.x, dy = to.y - pos.y
        if abs(dy) < 2 {
            if abs(dx) > 420 { jet(to: p, x: to.x) }                                       // far along: rockets
            else { walk(to: to.x, speed: abs(dx) > 200 ? WALK_SPEED * 2.5 : WALK_SPEED) }
            return
        }
        if d < 170 { hop(to: to); targetPerch = nil; return }
        if dy < 0 { jet(to: p, x: to.x); return }                                          // up: rockets
        if abs(dx) > dy * 0.8 && abs(dx) > 160 { glide(to: to) }                          // down and across: glider
        else { chute(to: to) }                                                            // down: parachute
    }

    func walk(to x: CGFloat, speed: CGFloat) {
        facingLeft = x < pos.x
        startMotion(.walk(to: x, speed: speed))
        setAnim("walk")
    }

    func hop(to p: CGPoint) {
        facingLeft = p.x < pos.x
        setAnim("stretch")
        let here = pos
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            guard !self.dragging else { return }
            self.startMotion(.hop(from: here, to: p, start: CACurrentMediaTime(), dur: 0.35 + Double(hypot(p.x - here.x, p.y - here.y)) / 1600))
            self.setAnim("air")
        }
    }

    // Arriving from off screen: parachute down from the top, glide in from a top corner, or (when the
    // spot runs to the screen's edge) walk in from the side.
    func enter(to p: CGPoint, perch: Perch) {
        let s = screenAt(p) ?? NSScreen.main!
        let f = cgVisible(s)
        stopMotion(); view.chute = false; view.glider = false; view.thrust = false
        window.alphaValue = 1
        targetPerch = perch
        var ways = ["chute", "glide"]
        let nearLeft = perch.minX - f.minX < 90, nearRight = f.maxX - perch.maxX < 90
        if nearLeft || nearRight { ways += ["walk", "walk"] }
        switch ways.randomElement()! {
        case "walk":
            let fromLeft = nearLeft && (!nearRight || Bool.random())
            pos = CGPoint(x: fromLeft ? f.minX - 30 : f.maxX + 30, y: p.y); prevPos = pos; place()
            if !hidden { window.orderFrontRegardless() }
            facingLeft = !fromLeft
            startMotion(.walk(to: p.x, speed: WALK_SPEED * 2.2)); setAnim("walk")
        case "glide":
            let fromLeft = p.x - f.minX > f.maxX - p.x            // come from the far side, so the swoop is long
            pos = CGPoint(x: fromLeft ? f.minX - 30 : f.maxX + 30, y: f.minY + 40); prevPos = pos; place()
            if !hidden { window.orderFrontRegardless() }
            facingLeft = !fromLeft
            glide(to: p)
        default:
            pos = CGPoint(x: p.x + CGFloat.random(in: -60...60), y: f.minY - 10); prevPos = pos; place()
            if !hidden { window.orderFrontRegardless() }
            chute(to: p, speed: max(CHUTE_SPEED, (p.y - pos.y) / 3.2))  // a long drop from the top: not forever
        }
    }

    // fly the glide suit from here to a spot below (a gentle swoop)
    func glide(to to: CGPoint) {
        let from = pos
        let ctrl = CGPoint(x: from.x + (to.x - from.x) * 0.6, y: from.y + (to.y - from.y) * 0.2)
        let dist = hypot(to.x - from.x, to.y - from.y)
        facingLeft = to.x < from.x
        view.glider = true; view.wingOut = 1; view.needsDisplay = true
        startMotion(.glide(from: from, ctrl: ctrl, to: to, start: CACurrentMediaTime(), dur: Double(max(0.8, min(3.2, dist / (GLIDE_SPEED * 0.8))))))
        setAnim("fall")
    }

    // first appearance / another screen: fades in under the parachute just above the spot
    func parachuteIn(to p: CGPoint) {
        let s = screenAt(p) ?? NSScreen.main!
        let drop = min(160, max(0, p.y - cgFrame(s).minY - window.frame.height))
        window.alphaValue = 0
        pos = CGPoint(x: p.x, y: p.y - drop); prevPos = pos
        place()
        if !hidden { window.orderFrontRegardless() }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.25; window.animator().alphaValue = 1 }
        if drop < 8 { stopMotion(); setAnim("idle"); return }
        chute(to: p)
    }

    func chute(to p: CGPoint, speed: CGFloat = CHUTE_SPEED) {
        view.chuteOpen = 0
        view.chute = true; view.glider = false; view.thrust = false; view.needsDisplay = true
        let dur = max(0.6, Double(abs(p.y - pos.y) / speed))
        startMotion(.chute(from: pos, to: p, start: CACurrentMediaTime(), dur: dur))
        setAnim("cheer_up", for: 3600)
    }

    func jet(to p: Perch, x: CGFloat? = nil) {
        view.flameLen = 9                                     // a big burst at takeoff
        targetPerch = p
        let tx = min(max(x ?? pos.x, p.minX), p.maxX)
        view.thrust = true; view.chute = false; view.glider = false; view.needsDisplay = true
        startMotion(.jet(v: .zero, to: CGPoint(x: tx, y: p.y)))
        setAnim("idle", for: 3600)
    }

    // Flung and still in the air: save himself. A long way down → glider or a parachute drifting on
    // the way he was going; a window up ahead → now and then rockets up onto it.
    func rescue() {
        let floor = perchBelow(x: pos.x, y: pos.y)
        let fall = floor.y - pos.y
        if fall < 140 { startGlide(); return }
        let up = perchBelow(x: pos.x, y: pos.y - 320)
        if up.kind == "window", up.y < pos.y - 20, up.y < floor.y - 30, Double.random(in: 0..<1) < 0.35 {
            jet(to: up, x: pos.x); return
        }
        if Double.random(in: 0..<1) < 0.4 {
            let dir: CGFloat = facingLeft ? -1 : 1
            let tx = min(max(pos.x + dir * min(240, fall * 0.6), floor.minX), floor.maxX)
            targetPerch = floor
            chute(to: CGPoint(x: tx, y: floor.y))
        } else { startGlide() }
    }

    func startGlide() {
        let p = perchBelow(x: pos.x, y: pos.y)
        targetPerch = p
        let to = CGPoint(x: min(max(pos.x + (facingLeft ? -1 : 1) * 60, p.minX), p.maxX), y: p.y)
        let from = pos
        let dist = hypot(to.x - from.x, to.y - from.y)
        // a gentle swoop: the control point sits ahead and level, so he sails out then settles onto the edge
        let ctrl = CGPoint(x: from.x + (to.x - from.x) * 0.6, y: from.y + (to.y - from.y) * 0.25)
        view.glider = true; view.needsDisplay = true
        startMotion(.glide(from: from, ctrl: ctrl, to: to, start: CACurrentMediaTime(), dur: Double(max(0.7, min(2.6, dist / GLIDE_SPEED)))))
        setAnim("fall")
    }

    // ---------- trail ----------
    var trailing: Bool { if case .fling = motion { return true }; if case .glide = motion { return true }; return false }

    func updateTrail(_ now: Double) {
        if case .jet(let v, _) = motion, view.thrust, now - lastPuff > (hypot(v.dx, v.dy) < 260 ? 0.08 : 0.2) {
            lastPuff = now
            // right at each flame's tip (which bends with his motion), then left hanging in the air
            let len = view.flameLen
            let tipX = (view.flameLean * 0.55) * len * PIXEL, tipY = (len - 5) * PIXEL + 2
            for nx: CGFloat in [-19, 19] {
                trail.puffs.append((CGPoint(x: pos.x + nx + tipX, y: pos.y + tipY),
                                    now, CGVector(dx: CGFloat.random(in: -4...4), dy: CGFloat.random(in: 4...14))))
            }
        }
        trail.puffs.removeAll { now - $0.1 > 0.6 }
        if trailing {
            let c = CGPoint(x: pos.x, y: pos.y - 14)
            if let last = trail.dots.last, hypot(last.0.x - c.x, last.0.y - c.y) < 5 {} else { trail.dots.append((c, now)) }
        }
        trail.dots.removeAll { now - $0.1 > 0.5 }
        if trail.dots.isEmpty && trail.puffs.isEmpty { if trailWin.isVisible { trailWin.orderOut(nil) }; return }
        // keep the trail window centred on him
        let w: CGFloat = 800
        let o = CGPoint(x: (pos.x - w / 2).rounded(), y: (pos.y - w / 2).rounded())
        if o != trail.origin {
            trail.origin = o
            trailWin.setFrameOrigin(NSPoint(x: o.x, y: primaryHeight() - o.y - w))
        }
        if !trailWin.isVisible && !hidden { trailWin.orderFrontRegardless(); window.orderFrontRegardless() }
        trail.needsDisplay = true
    }

    func endTrail() {
        // the dots fade by themselves; keep ticking a moment so they do
        if !trail.dots.isEmpty || !trail.puffs.isEmpty {
            Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] t in
                guard let self = self else { t.invalidate(); return }
                if self.moving { t.invalidate(); return }
                self.updateTrail(CACurrentMediaTime())
                if self.trail.dots.isEmpty && self.trail.puffs.isEmpty { t.invalidate() }
            }
        }
    }

    // ---------- pick up, throw, click ----------
    func pointerCG() -> CGPoint {
        if let f = FAKE_POINTER { return f }        // test hook (Debug.swift "pointer")
        let m = NSEvent.mouseLocation; return CGPoint(x: m.x, y: primaryHeight() - m.y)
    }

    // Is this screen point on one of Clawd's own pixels (±1 art px of slack)?
    func onClawd(_ pt: CGPoint) -> Bool {
        if hidden || window.alphaValue < 0.5 { return false }
        let f = window.frame
        let topCG = primaryHeight() - f.maxY
        let lx = pt.x - f.minX, ly = pt.y - topCG
        guard lx >= 0, ly >= 0, lx < f.width, ly < f.height else { return false }
        var ax = Int(lx / PIXEL), ay = Int(ly / PIXEL) - CHUTE_ROWS
        if view.mirrored { ax = atlas.cellW - 1 - ax }
        return atlas.opaque(cell: cellIndex, x: ax, y: ay, slack: 1)
    }

    func hover() {
        if dragging { return }
        let on = onClawd(pointerCG())
        if on != catching { catching = on; window.ignoresMouseEvents = !on }
    }

    func grab() {
        cancelRoutine()
        dragging = true; dragMoved = 0; grabAt = Date(); lingerSince = nil
        let pt = pointerCG()
        grabOffset = CGVector(dx: pos.x - pt.x, dy: pos.y - pt.y)
        samples = [(pt, CACurrentMediaTime())]
        if !moving { homePerch = perch }
        asleep = false
        motion = .held; link?.isPaused = true
        view.chute = false; view.glider = false; view.thrust = false; view.bank = 0
        setAnim("startled", for: 0.25, then: "held")
    }

    func drag() {
        guard dragging else { return }
        let pt = pointerCG(), now = CACurrentMediaTime()
        if let last = samples.last { dragMoved += hypot(pt.x - last.0.x, pt.y - last.0.y) }
        samples.append((pt, now)); samples.removeAll { now - $0.1 > 0.3 }
        // 1:1 with the pointer, moved right now (no waiting for a frame)
        pos = CGPoint(x: pt.x + grabOffset.dx, y: pt.y + grabOffset.dy); prevPos = pos
        place()
        if anim != "held" && anim != "startled" { setAnim("held") }
    }

    // Release velocity: from the drag samples of the last ~70 ms (0 if the pointer had stopped).
    func releaseVelocity() -> CGVector {
        let now = CACurrentMediaTime()
        guard let last = samples.last, now - last.1 < 0.05 else { return .zero }
        let recent = samples.filter { last.1 - $0.1 <= RELEASE_WINDOW }
        guard let first = recent.first, last.1 - first.1 > 0.008 else { return .zero }
        let dt = CGFloat(last.1 - first.1)
        return CGVector(dx: (last.0.x - first.0.x) / dt, dy: (last.0.y - first.0.y) / dt)
    }

    func release() {
        guard dragging else { return }
        dragging = false
        motion = .none
        if dragMoved < 4 && Date().timeIntervalSince(grabAt) < 0.6 {   // a click, not a drag
            setAnim("idle"); react(); hover(); return
        }
        throwWith(releaseVelocity())
        hover()
    }

    func throwWith(_ v0: CGVector) {
        var v = v0
        let speed = hypot(v.dx, v.dy)
        manualPerch = true
        if speed >= THROW_MIN_SPEED {
            let k = min(1, 2800 / speed); v.dx *= k; v.dy *= k                   // cap wild flicks
            if v.dy > 0 && v.dy > abs(v.dx) * 1.2 {                              // thrown down: falls, then jetpacks home
                let floor = perchBelow(x: pos.x, y: pos.y)
                setAnim("startled")
                startMotion(.drop(v: v, floor: floor, home: homePerch))
            } else if speed > 2300 {                                             // thrown really hard: no time to catch himself, crashes, dizzy
                facingLeft = v.dx < 0
                let f = cgFrame(screenAt(pos) ?? NSScreen.main!)
                let lx = min(max(pos.x + v.dx * 0.5, f.minX + BODY_W), f.maxX - BODY_W)
                tumbling = true; tumbleStart = CACurrentMediaTime(); rescueTried = false
                setAnim("startled")
                startMotion(.drop(v: v, floor: perchBelow(x: lx, y: pos.y), home: nil))
            } else {                                                              // thrown: sails off, then glides down
                facingLeft = v.dx < 0
                setAnim("air")
                trail.dots.removeAll()
                startMotion(.fling(v: v, start: CACurrentMediaTime()))
            }
        } else {                                                                  // put down gently
            let p = perchBelow(x: pos.x, y: pos.y)
            let to = CGPoint(x: min(max(pos.x, p.minX), p.maxX), y: p.y)
            targetPerch = p
            if p.y - pos.y < 6 { pos = to; prevPos = to; place(); land(soft: true) }
            else if p.y - pos.y < 40 { hop(to: to); perch = p; targetPerch = nil }
            else { chute(to: to) }
        }
    }

    // A click: an immediate little laptop break (like the Claude app's Clawd), or — if he's already
    // busy with one — a happy reaction.
    func react() {
        if routine != 0 { cancelRoutine(); happy(); return }
        guard free || anim == "held" else { return }
        stopMotion()
        lingerSince = nil
        if asleep { wakeUp(); return }
        happy()      // 18 Dec: his call, our hand-drawn laptop bit is gone
    }

    func happy() {
        let pick = ["wave", "bounce", "joy", "giggle", "thumbs_up", "laugh"].randomElement()!
        setAnim(pick, for: max(0.8, min(length(pick), 2.0)), then: restAnim())
    }

    // Like the Claude app's own Clawd when clicked, timed from a screen recording: turns side-on,
    // winks, pulls out a tiny laptop, hunches over it typing with a quick bob, then pops up, glances
    // back over his shoulder and is himself again. About 0.15 + 0.45 + 0.35 + 1.9 + 0.5 s.
    func laptopBreak() {
        facingLeft = true                        // like the reference: side-on, facing left
        let lap: (Int) -> () -> Void = { st in { self.view.laptop = st; self.view.needsDisplay = true } }
        let steps: [(Double, () -> Void)] = [
            (0.15, { self.setAnim("side", for: 30) }),
            (0.45, { self.setAnim("side_wink", for: 30) }),
            (0.09, { self.setAnim("side", for: 30); lap(3)() }),
            (0.08, lap(1)),
            (0.18, lap(2)),
            (1.9, { self.setAnim("hunch", for: 30) }),
            (0.08, { self.setAnim("side", for: 30); lap(2)() }),
            (0.18, { self.facingLeft = false; self.render(); lap(1)() }),     // a glance back over his shoulder
            (0.2, { self.facingLeft = true; self.setAnim("side_wink", for: 30); lap(-1)() }),
        ]
        runRoutine(steps) { self.facingLeft = false; self.setAnim(self.restAnim()) }
    }

    // Steps run on an absolute schedule (start + the sum of the durations so far), so a late timer never
    // adds up into a slow routine.
    func runRoutine(_ steps: [(Double, () -> Void)], done: @escaping () -> Void) {
        routine += 1
        let token = routine
        routineStart = CACurrentMediaTime()
        var due = routineStart
        var i = 0
        func next() {
            guard routine == token else { return }
            let now = CACurrentMediaTime()
            while i < steps.count && now >= due - 0.004 {
                steps[i].1(); due += steps[i].0; i += 1
                if routine != token { return }
            }
            if i >= steps.count && now >= due - 0.004 { routine = 0; routineTook = now - routineStart; scheduleIdle(); done(); return }
            let t = Timer(timeInterval: max(0.001, due - now), repeats: false) { _ in next() }
            t.tolerance = 0
            RunLoop.main.add(t, forMode: .common)
        }
        next()
    }

    func cancelRoutine() {
        guard routine != 0 else { return }
        routine = 0
        view.laptop = -1; view.needsDisplay = true
    }

    // ---------- follow the window, notice the pointer ----------
    func follow() {
        if hidden { return }
        followWindow()
        hover()
        noticePointer()
    }

    // While his window is being dragged, ride it at 60 Hz (the 4 Hz poll alone stutters); drop back
    // to the slow poll once it has been still for half a second.
    func kickFollow() {
        guard let p = perch, p.windowID > 0, !hidden else { return }
        lastWinMove = CACurrentMediaTime()
        if fastFollow != nil { return }
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let self = self else { t.invalidate(); return }
            self.followWindow()
            if CACurrentMediaTime() - self.lastWinMove > 0.5 { t.invalidate(); self.fastFollow = nil }
        }
        RunLoop.main.add(t, forMode: .common)
        fastFollow = t
    }

    func followWindow() {
        if hidden { return }
        if let p = perch, p.windowID > 0, !dragging {
            if case .none = motion {} else if case .walk = motion {} else { return }
            guard let r = windowRect(p.windowID) else { manualPerch = false; refreshPerch(); return }
            let dx = r.minX - p.winX, dy = r.minY - p.winY
            if abs(dx) > 0.5 || abs(dy) > 0.5 {
                pos.x += dx; pos.y += dy; prevPos = pos
                if case .walk(let tx, let sp) = motion { motion = .walk(to: tx + dx, speed: sp) }
                place()
                // the window took him off every screen: don't ride it any further, find a new spot
                if !onAnyScreen() { rescueIfOffScreen(); refreshPerch(); return }
                perch!.y += dy; perch!.winX = r.minX; perch!.winY = r.minY; perch!.minX += dx; perch!.maxX += dx
                if p.kind == "window" { perch!.maxX = min(perch!.maxX, r.maxX - BODY_W / 2 - 6) }
                if pos.x > perch!.maxX, free { pos.x = perch!.maxX; prevPos = pos; place() }
                if p.kind == "element" { elementCache = nil }        // re-measure the box once it's settled
                kickFollow()
            }
        }
    }

    // He looks at the pointer when it's near; only if it sits right on him for a while does he step aside.
    func noticePointer() {
        guard free else { lingerSince = nil; return }
        let pt = pointerCG()
        let near = hypot(pt.x - pos.x, pt.y - (pos.y - BODY_H / 2)) < NEAR
        let calm = ["idle", "sit", "look_l", "look_r", "blink"].contains(anim)
        if near && calm && !asleep && !busy {
            let want = pt.x < pos.x - 4 ? (facingLeft ? "look_r" : "look_l") : (pt.x > pos.x + 4 ? (facingLeft ? "look_l" : "look_r") : "idle")
            if anim != want { setAnim(want) }
            lookingAtPointer = true
        } else if lookingAtPointer && !near {
            lookingAtPointer = false
            if anim.hasPrefix("look") { setAnim("idle") }
        }
        if onClawd(pt) {
            if lingerSince == nil { lingerSince = Date() }
            if Date().timeIntervalSince(lingerSince!) > LINGER_STEP_ASIDE, let p = perch {
                lingerSince = nil
                let dir: CGFloat = pt.x <= pos.x ? 1 : -1
                var tx = min(max(pos.x + dir * 50, p.minX), p.maxX)
                if abs(tx - pos.x) < 20 { tx = min(max(pos.x - dir * 50, p.minX), p.maxX) }
                if abs(tx - pos.x) >= 20 { walk(to: tx, speed: WALK_SPEED) }
            }
        } else { lingerSince = nil }
    }

    // ---------- moods: Claude busy, sleepy ----------
    func newestMTime(_ dir: String) -> Date? {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return nil }
        var best: Date?
        for n in names {
            if let a = try? FileManager.default.attributesOfItem(atPath: (dir as NSString).appendingPathComponent(n)),
               let m = a[.modificationDate] as? Date, best == nil || m > best! { best = m }
        }
        return best
    }

    func claudeActivity() -> Date? {
        let d = Date(), df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"; let day = df.string(from: d)
        df.dateFormat = "yyyy/MM/dd"; let path = df.string(from: d)
        var seen: [Date?] = [claudeCodeActivity()]
        if let root = WATCH_ROOT {
            seen.append((try? FileManager.default.attributesOfItem(atPath: "\(root)/logs/hand/\(day).log"))?[.modificationDate] as? Date)
            seen.append(newestMTime("\(root)/logs/sessions/\(path)"))
        }
        return seen.compactMap { $0 }.max()
    }

    // Claude Code appends to ~/.claude/projects/<project>/<session>.jsonl as it works: the newest mtime
    // there says whether it's busy. File stats only, every 3 s; nothing is read.
    func claudeCodeActivity() -> Date? {
        let fm = FileManager.default
        guard let projects = try? fm.contentsOfDirectory(atPath: CLAUDE_PROJECTS) else { return nil }
        var best: Date?
        for p in projects {
            let dir = (CLAUDE_PROJECTS as NSString).appendingPathComponent(p)
            guard let names = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for n in names where n.hasSuffix(".jsonl") {
                if let m = (try? fm.attributesOfItem(atPath: (dir as NSString).appendingPathComponent(n)))?[.modificationDate] as? Date,
                   best == nil || m > best! { best = m }
            }
        }
        return best
    }

    func checkMoods() {
        if hidden { return }
        let now = Date()
        if ProcessInfo.processInfo.environment["BUDDY_WATCH"] != "0", let a = claudeActivity(), now.timeIntervalSince(a) < 25 { lastBusySeen = now }
        let nowBusy = now.timeIntervalSince(lastBusySeen) < 25
        if nowBusy != busy {
            busy = nowBusy
            if busy {
                busySince = now
                busyAnim = ["think", "idea", "coffee", "duck"].randomElement()!
                if asleep { wakeUp() }
                if free { setAnim(busyAnim) }
            } else if free {
                let c = ["celebrate", "joy", "thumbs_up", "stretch_up", "idle", "idle"].randomElement()!
                setAnim(c, for: max(1, min(length(c), 2.5)), then: "idle")
            }
        } else if busy, now.timeIntervalSince(busySince) > 45 {        // a little variety while he works
            busySince = now
            busyAnim = ["think", "idea", "coffee", "duck"].randomElement()!
            if free { setAnim(busyAnim) }
        }
        // sleepy: at night (23:00–06:00) or after 10 min without any input; wake when he's back
        let idleSecs = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        let hour = Calendar.current.component(.hour, from: now)
        let night = hour >= 23 || hour < 6
        if !asleep && !busy && free && (idleSecs > 600 || (night && idleSecs > 90)) {
            asleep = true
            setAnim("yawn", for: length("yawn"), then: "sleep")   // sleep loops until he wakes
        } else if asleep && idleSecs < 3 && !night {
            wakeUp()
        }
    }

    func wakeUp() {
        asleep = false
        guard free else { return }
        if Bool.random() { setAnim("wake", for: length("wake"), then: "stretch_up", thenFor: length("stretch_up")) }
        else { setAnim("wake", for: length("wake"), then: restAnim()) }
    }

    // ---------- a little life (low, gentle frequency) ----------
    func scheduleIdle() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: Double.random(in: IDLE_MIN...IDLE_MAX), repeats: false) { [weak self] _ in
            self?.idleMoment(); self?.scheduleIdle()
        }
    }

    func idleMoment() {
        guard !hidden, free, !busy, !asleep, !lookingAtPointer, let p = perch else { return }
        guard anim == "idle" || anim == "sit" else { return }
        // weights: mostly tiny things, sometimes a little activity
        let menu: [(Double, () -> Void)] = [
            (30, { self.setAnim("blink", for: 0.14, then: self.anim == "sit" ? "sit" : "idle") }),
            (9, { let tx = min(max(self.pos.x + CGFloat.random(in: -30...30), p.minX), p.maxX); if abs(tx - self.pos.x) > 4 { self.walk(to: tx, speed: WALK_SPEED) } }),
            (7, { self.setAnim(Bool.random() ? "look_l" : "look_r", for: 1.6) }),
            (6, { self.setAnim("sit", for: Double.random(in: 8...25)) }),
            (5, { self.peek(p) }),
            (4, { self.setAnim("turn", for: self.length("turn")) }),
            (3, { self.setAnim("music", for: Double.random(in: 6...14)) }),
            (3, { self.setAnim("read", for: Double.random(in: 10...20)) }),
            (3, { self.setAnim("tea", for: self.length("tea")) }),
            (2, { self.setAnim("donut", for: self.length("donut")) }),
            (2, { self.setAnim("bubbles", for: self.length("bubbles")) }),
            (2, { self.setAnim("yoyo", for: self.length("yoyo")) }),
            (2, { self.setAnim("meditate", for: Double.random(in: 6...12)) }),
            (2, { self.setAnim("daydream", for: self.length("daydream")) }),
            (2, { self.setAnim("armchair", for: Double.random(in: 6...12)) }),
            (2, { self.setAnim("stretch_up", for: self.length("stretch_up")) }),
            (1.5, { self.setAnim("sneeze", for: self.length("sneeze")) }),
            (1.5, { self.setAnim("hiccup", for: self.length("hiccup")) }),
            (1.5, { self.setAnim("wave", for: 1.2) }),
            (1.5, { self.setAnim(["celebrate", "joy", "skip"].randomElement()!, for: 2.0) }),
        ]
        let total = menu.reduce(0) { $0 + $1.0 }
        var r = Double.random(in: 0..<total)
        for (w, f) in menu { if r < w { f(); return }; r -= w }
    }

    func peek(_ p: Perch) {   // amble to the nearer end of the edge and look over it
        let toLeft = (pos.x - p.minX) < (p.maxX - pos.x)
        let end = toLeft ? p.minX : p.maxX
        walk(to: end, speed: WALK_SPEED)
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(abs(end - pos.x) / WALK_SPEED) + 0.2) {
            if self.free { self.facingLeft = false; self.setAnim(toLeft ? "look_l" : "look_r", for: 2.2) }
        }
    }

    // ---------- status (so Claude can tell whether Accessibility is on without asking him) ----------
    func writeStatus() {
        let ax = hasAX()
        if ax == lastAXState { return }
        lastAXState = ax
        let dir = (NSHomeDirectory() as NSString).appendingPathComponent("Library/Application Support/Buddy")
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let j: [String: Any] = ["accessibility": ax, "pid": Int(getpid()), "since": ISO8601DateFormatter().string(from: Date())]
        if let d = try? JSONSerialization.data(withJSONObject: j) {
            try? d.write(to: URL(fileURLWithPath: (dir as NSString).appendingPathComponent("status.json")), options: .atomic)
        }
        updateMenu()
    }

    // ---------- hiding ----------
    func setHidden(_ h: Bool, for dur: Double? = nil) {
        hidden = h
        hiddenUntil = h ? dur.map { Date().addingTimeInterval($0) } : nil
        if h { window.orderOut(nil); trailWin.orderOut(nil); window.ignoresMouseEvents = true; catching = false }
        else { window.alphaValue = 1; window.orderFrontRegardless(); perch = nil; manualPerch = false; refreshPerch() }
        updateTicker()
        updateMenu()
    }
    @objc func toggle() { setHidden(!hidden) }
    @objc func hideHour() { setHidden(true, for: 3600) }

    func makeMenu() {
        let si = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        si.button?.image = menuIcon(atlas)
        si.button?.toolTip = "Buddy"
        statusItem = si
        updateMenu()
    }

    func updateMenu() {
        guard let si = statusItem else { return }
        let m = NSMenu()
        let t = NSMenuItem(title: hidden ? "Show Buddy" : "Hide Buddy", action: #selector(toggle), keyEquivalent: "b")
        t.keyEquivalentModifierMask = [.control, .option, .command]; t.target = self; m.addItem(t)
        let h = NSMenuItem(title: "Hide for an hour", action: #selector(hideHour), keyEquivalent: ""); h.target = self; m.addItem(h)
        m.addItem(.separator())
        m.addItem(withTitle: "Click him, drag him, throw him", action: nil, keyEquivalent: "")
        if hasAX() { m.addItem(withTitle: "Perches on text boxes: on", action: nil, keyEquivalent: "") }
        else { let a = NSMenuItem(title: "Let him stand on text boxes…", action: #selector(askAX), keyEquivalent: ""); a.target = self; m.addItem(a) }
        m.addItem(withTitle: "Art: Clawd 400 by 风花叶, CC BY 4.0", action: nil, keyEquivalent: "")
        m.addItem(.separator())
        let q = NSMenuItem(title: "Quit Buddy", action: #selector(quit), keyEquivalent: "q"); q.target = self; m.addItem(q)
        si.menu = m
    }

    // Accessibility is optional: it only lets him stand on the box you type in. macOS shows its own prompt.
    @objc func askAX() {
        let opt = kAXTrustedCheckOptionPrompt.takeUnretainedValue()
        _ = AXIsProcessTrustedWithOptions([opt: true] as CFDictionary)
    }

    // A clean exit: the launch agent won't restart him until the next login.
    @objc func quit() { NSApp.terminate(nil) }

    func registerHotkey() {   // ⌃⌥⌘B
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, ud in
            let b = Unmanaged<Buddy>.fromOpaque(ud!).takeUnretainedValue()
            DispatchQueue.main.async { b.toggle() }
            return noErr
        }, 1, &spec, me, nil)
        var ref: EventHotKeyRef?
        RegisterEventHotKey(UInt32(kVK_ANSI_B), UInt32(cmdKey | optionKey | controlKey),
                            EventHotKeyID(signature: OSType(0x42554459), id: 1), GetApplicationEventTarget(), 0, &ref)
    }
}
