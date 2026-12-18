// Buddy — Record.swift
// README GIFs straight from the real drawing code (test hook only, via BUDDY_DEBUG_FIFO):
//   rec PATH.gif SECONDS [X Y W H]   record Buddy + his trail at 25 fps, then write an animated GIF.
// Without a region the GIF frames everything he passed through. A mock window is drawn under his
// final perch so he has something to stand on. Works offscreen (cacheDisplay), nothing is captured.
import AppKit
import ImageIO
import UniformTypeIdentifiers

private struct RecFrame { let body: CGImage?; let bodyAt: CGPoint; let trail: CGImage?; let trailAt: CGPoint; let pointer: CGPoint?; let t: Double }
private var recFrames: [RecFrame] = []
private var recTimer: DispatchSourceTimer?

extension Buddy {
    private func snapshot(_ v: NSView) -> CGImage? {
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
        v.cacheDisplay(in: v.bounds, to: rep)
        return rep.cgImage
    }

    func record(_ f: [String]) {
        guard f.count >= 3, let secs = Double(f[2]) else { return }
        let out = f[1]
        let region: CGRect? = f.count >= 7 ? CGRect(x: Double(f[3]) ?? 0, y: Double(f[4]) ?? 0,
                                                     width: Double(f[5]) ?? 300, height: Double(f[6]) ?? 200) : nil
        recFrames = []
        recTimer?.cancel()
        let start = CACurrentMediaTime()
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main)   // strict: no timer coalescing
        t.schedule(deadline: .now(), repeating: .milliseconds(40), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in
            guard let self = self else { t.cancel(); return }
            let wf = self.window.frame, tf = self.trailWin.frame, ph = primaryHeight()
            recFrames.append(RecFrame(body: self.window.isVisible ? self.snapshot(self.view) : nil,
                                      bodyAt: CGPoint(x: wf.minX, y: ph - wf.maxY),
                                      trail: self.trailWin.isVisible ? self.snapshot(self.trail) : nil,
                                      trailAt: CGPoint(x: tf.minX, y: ph - tf.maxY), pointer: FAKE_POINTER, t: CACurrentMediaTime()))
            if CACurrentMediaTime() - start >= secs { t.cancel(); self.writeGif(out, region) }
        }
        t.resume()
        recTimer = t
    }

    private func writeGif(_ path: String, _ region: CGRect?) {
        let bodySize = view.bounds.size
        var box = region ?? .null
        if region == nil {
            for fr in recFrames where fr.body != nil { box = box.union(CGRect(origin: fr.bodyAt, size: bodySize)) }
            for fr in recFrames { if let p = fr.pointer { box = box.union(CGRect(x: p.x, y: p.y, width: 14, height: 20)) } }
            box = box.insetBy(dx: -24, dy: -16)
            if let py = perch?.y { box = box.union(CGRect(x: box.minX, y: py, width: box.width, height: 40)) }
            for w in STAGE_WINDOWS where w.intersects(box.insetBy(dx: -40, dy: -40)) { box = box.union(CGRect(x: w.minX - 14, y: w.minY - 10, width: w.width + 28, height: 50)) }
        }
        guard !box.isNull else { return }
        box = box.integral
        let scale: CGFloat = 2                                        // GIF px per pt (1 art px = 4 GIF px)
        let W = Int(box.width * scale), H = Int(box.height * scale)
        guard let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.gif.identifier as CFString,
                                                         recFrames.count, nil) else { return }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let cs = CGColorSpaceCreateDeviceRGB()
        let groundY = perch?.y
        var owed = 0.0                                                   // GIF delays are whole 1/100 s: carry the rest
        for (i, fr) in recFrames.enumerated() {
            let real = i + 1 < recFrames.count ? recFrames[i + 1].t - fr.t : 0.04   // each frame lasts as long as it really did
            let d = ((real + owed) * 100).rounded() / 100; owed += real - d
            let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: max(0.02, d)]] as CFDictionary
            guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            ctx.interpolationQuality = .none
            ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: scale, y: -scale)   // top-left origin, in pt
            ctx.translateBy(x: -box.minX, y: -box.minY)
            ctx.setFillColor(CGColor(srgbRed: 0.94, green: 0.93, blue: 0.90, alpha: 1)); ctx.fill(box)    // warm desktop
            let wins = !STAGE_WINDOWS.isEmpty ? STAGE_WINDOWS
                     : groundY.map { [CGRect(x: box.minX + 14, y: $0, width: box.width - 28, height: box.maxY - $0 + 20)] } ?? []
            for win in wins {                                           // mock windows he stands on
                ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                ctx.addPath(CGPath(roundedRect: win, cornerWidth: 9, cornerHeight: 9, transform: nil)); ctx.fillPath()
                ctx.setStrokeColor(CGColor(srgbRed: 0.80, green: 0.78, blue: 0.74, alpha: 1)); ctx.setLineWidth(1)
                ctx.addPath(CGPath(roundedRect: win.insetBy(dx: 0.5, dy: 0.5), cornerWidth: 9, cornerHeight: 9, transform: nil)); ctx.strokePath()
                for (i, c) in [(0.99, 0.37, 0.34), (0.99, 0.74, 0.18), (0.16, 0.78, 0.25)].enumerated() {
                    ctx.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1))
                    ctx.fillEllipse(in: CGRect(x: win.minX + 10 + CGFloat(i) * 14, y: win.minY + 9, width: 9, height: 9))
                }
            }
            func put(_ img: CGImage?, _ at: CGPoint, _ size: CGSize) {
                guard let img = img else { return }
                ctx.saveGState()
                ctx.translateBy(x: at.x, y: at.y + size.height); ctx.scaleBy(x: 1, y: -1)
                ctx.draw(img, in: CGRect(origin: .zero, size: size))
                ctx.restoreGState()
            }
            put(fr.trail, fr.trailAt, trail.bounds.size)
            put(fr.body, fr.bodyAt, bodySize)
            if let p = fr.pointer {                                     // the pretend mouse: a classic arrow
                let a = CGMutablePath()
                for (i, q) in [(0.0, 0.0), (0, 16), (4, 12.5), (7, 19), (9.5, 18), (6.6, 11.6), (12, 11.6)].enumerated() {
                    let pt = CGPoint(x: p.x + q.0, y: p.y + q.1); if i == 0 { a.move(to: pt) } else { a.addLine(to: pt) }
                }
                a.closeSubpath()
                ctx.addPath(a); ctx.setFillColor(CGColor(gray: 0, alpha: 1)); ctx.fillPath()
                ctx.addPath(a); ctx.setStrokeColor(CGColor(gray: 1, alpha: 1)); ctx.setLineWidth(1.2); ctx.setLineJoin(.round); ctx.strokePath()
            }
            if let img = ctx.makeImage() { CGImageDestinationAddImage(dest, img, frameProps) }
        }
        CGImageDestinationFinalize(dest)
        recFrames = []
    }
}
