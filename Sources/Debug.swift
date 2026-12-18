// Buddy — Debug.swift
// Test hooks, only when BUDDY_DEBUG_FIFO is set (never in the launch agent). Commands, one per line:
//   state            write a JSON snapshot to BUDDY_DEBUG_STATE
//   probe X Y        is this screen point on Clawd? (written into the snapshot)
//   click | drop | throw VX VY | busy | idle-moment | rec PATH.gif SECONDS [X Y W H] (Record.swift)
import AppKit

var FAKE_POINTER: CGPoint?

extension Buddy {
    func startDebugFifo() {
        guard let path = ProcessInfo.processInfo.environment["BUDDY_DEBUG_FIFO"] else { return }
        unlink(path); mkfifo(path, 0o600)
        Thread {
            let fd = open(path, O_RDWR)
            var pending = "", buf = [UInt8](repeating: 0, count: 1024)
            while fd >= 0 {
                let n = read(fd, &buf, buf.count); if n <= 0 { continue }
                pending += String(decoding: buf[0..<n], as: UTF8.self)
                while let nl = pending.firstIndex(of: "\n") {
                    let line = String(pending[..<nl]); pending = String(pending[pending.index(after: nl)...])
                    DispatchQueue.main.async { self.debug(line) }
                }
            }
        }.start()
    }

    func debug(_ line: String) {
        let f = line.split(separator: " ").map(String.init)
        guard let cmd = f.first else { return }
        var probe: Bool? = nil
        switch cmd {
        case "probe": if f.count >= 3, let x = Double(f[1]), let y = Double(f[2]) { probe = onClawd(CGPoint(x: x, y: y)) }
        case "click": react()
        case "drop":  homePerch = perch; motion = .none; throwWith(.zero)
        case "throw":
            if f.count >= 3, let vx = Double(f[1]), let vy = Double(f[2]) { homePerch = perch; motion = .none; throwWith(CGVector(dx: vx, dy: vy)) }
        case "snap":   // snap PATH: render the trail window with Buddy composited in, as a PNG
            if f.count >= 2 {
                let w = trail.bounds.width
                if trail.dots.isEmpty { trail.origin = CGPoint(x: (pos.x - w / 2).rounded(), y: (pos.y - w / 2).rounded()) }
                let img = NSImage(size: NSSize(width: w, height: w))
                img.lockFocusFlipped(true)
                NSColor(white: 0.12, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: w, height: w).fill()
                trail.draw(trail.bounds)
                if let ctx = NSGraphicsContext.current?.cgContext {
                    ctx.saveGState()
                    let fx = window.frame.minX, fy = primaryHeight() - window.frame.maxY
                    ctx.translateBy(x: fx - trail.origin.x, y: fy - trail.origin.y)
                    view.draw(view.bounds)
                    ctx.restoreGState()
                }
                img.unlockFocus()
                if let t = img.tiffRepresentation, let r = NSBitmapImageRep(data: t), let png = r.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: f[1]))
                }
            }
        case "rec": record(f)
        case "pointer":   // pointer X Y: a pretend mouse (drawn in rec GIFs); drags him if he's held. "pointer" alone: real mouse
            if f.count >= 3, let x = Double(f[1]), let y = Double(f[2]) { FAKE_POINTER = CGPoint(x: x, y: y); if dragging { drag() } }
            else { FAKE_POINTER = nil }
        case "go":     // go X Y: travel (walk/hop/rockets/glide/parachute) to the window edge at or below (X, Y)
            if f.count >= 3, let x = Double(f[1]), let y = Double(f[2]) { travel(to: perchBelow(x: CGFloat(x), y: CGFloat(y) - 1)) }
        case "hold": grab()                          // as if picked up at the pointer (no real mouse)
        case "letgo": dragMoved = 50; release()
        case "laptop": asleep = false; stopMotion(); happy()
        case "stage":  // stage X Y W H [...]: fake windows for landings (and drawn in rec GIFs); "stage" alone clears
            STAGE_WINDOWS = stride(from: 1, to: f.count - 3, by: 4).compactMap { i in
                guard let x = Double(f[i]), let y = Double(f[i+1]), let w = Double(f[i+2]), let h = Double(f[i+3]) else { return nil }
                return CGRect(x: x, y: y, width: w, height: h) }
        case "at": if f.count >= 3, let x = Double(f[1]), let y = Double(f[2]) { stopMotion()
                view.chute = false; view.glider = false; view.thrust = false; view.chuteLand = -1; view.squash = 0; view.gogglesUp = false
                pos = CGPoint(x: x, y: y); prevPos = pos; place()
                perch = Perch(y: CGFloat(y), minX: CGFloat(x), maxX: CGFloat(x), kind: "element"); manualPerch = true }
        case "pose":   // pose NAME [jet|chute|tumble]: freeze a look for a screenshot
            if f.count >= 2 { stopMotion(); view.thrust = f.contains("jet"); view.chute = f.contains("chute"); view.glider = f.contains("glider")
                view.bank = f.contains("bank") ? 2 : 0; view.laptop = f.contains("lap") ? 2 : -1; view.gogglesUp = f.contains("goggles"); view.wingOut = 1; facingLeft = f.contains("left")
                setAnim(f[1], for: 30); view.needsDisplay = true }
        case "busy": lastBusySeen = Date(); checkMoods()
        case "idle-moment": idleMoment()
        default: break
        }
        guard let out = ProcessInfo.processInfo.environment["BUDDY_DEBUG_STATE"] else { return }
        var m = "none"
        switch motion { case .none: m = "none"; case .walk: m = "walk"; case .hop: m = "hop"; case .chute: m = "chute"
                        case .fling: m = "fling"; case .glide: m = "glide"; case .drop: m = "drop"; case .jet: m = "jet"; case .held: m = "held" }
        var j: [String: Any] = ["x": Double(pos.x), "y": Double(pos.y), "anim": anim, "motion": m, "manual": manualPerch,
                                "busy": busy, "asleep": asleep, "catching": catching, "thrust": view.thrust, "chute": view.chute, "glider": view.glider, "laptop": view.laptop, "routine": routine, "routineTook": routineTook, "frames": frameCount, "maxGapMs": frameMaxGap * 1000,
                                "winX": Double(window.frame.minX), "winY": Double(window.frame.minY),
                                "perchY": Double(perch?.y ?? -1), "perchWin": perch?.windowID ?? 0, "perchKind": perch?.kind ?? ""]
        if let p = probe { j["probe"] = p }
        if let d = try? JSONSerialization.data(withJSONObject: j) { try? d.write(to: URL(fileURLWithPath: out), options: .atomic) }
    }
}
