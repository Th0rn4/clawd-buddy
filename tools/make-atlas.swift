// make-atlas — build Buddy's sprite atlas from chosen Clawd 400 GIF frames (data only: ImageIO
// decodes the GIFs; nothing in the vendor folder is executed).
//
//   make-atlas <atlas.spec> <gif-dir> <out-dir>
//
// The GIFs are 480x480: the 40x40 native pixel grid scaled 12x. Each art pixel is sampled at the
// centre of its 12x12 block (exact nearest-neighbour). Each animation is placed in fixed CW x CH
// cells: centred on Clawd's body, with the lowest opaque pixel on the bottom row, so it plays in
// place and stands on the perch. Spec line:
//   name  gif  frames  [ms]  [loop] [track] [pad=N]
//   name  hand frame,frame…  [ms] [loop]   — Buddy's own drawings from hand-drawn.txt (next to the spec)
//     track  centre every frame on its own body (for walks/skips that travel across the GIF)
//     air    airborne: strip any baked-in ground line / drop shadow (grey pixels at or below his feet)
//     still  also bottom-align every frame on its own (the GIF moves him up/down; Buddy moves himself)
//     pad=N  keep only pixels within N art px of the body (drops captions, far confetti, numbers)
// Writes <out-dir>/atlas.png (one row of cells) and <out-dir>/anims.json.
import AppKit
import ImageIO

let a = CommandLine.arguments
guard a.count == 4 else { print("usage: make-atlas atlas.spec gif-dir out-dir"); exit(2) }
let G = 40, CW = 44, CH = 34

func gridFrames(_ path: String, _ idx: [Int]) -> [[UInt8]] {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { fatalError("can't read \(path)") }
    let n = CGImageSourceGetCount(src)
    return idx.map { i in
        guard i < n else { fatalError("\(path) has \(n) frames, asked for \(i)") }
        let img = CGImageSourceCreateImageAtIndex(src, i, nil)!
        let w = img.width, h = img.height
        let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let cell = w / G
        var out = [UInt8](repeating: 0, count: G * G * 4)
        for gy in 0..<G { for gx in 0..<G {
            let si = ((gy * cell + cell / 2) * w + gx * cell + cell / 2) * 4, o = (gy * G + gx) * 4
            for k in 0..<4 { out[o + k] = p[si + k] }
        } }
        return out
    }
}

// Clawd's body colour family (warm orange); used to find where the body is in a frame.
func isBody(_ g: [UInt8], _ x: Int, _ y: Int) -> Bool {
    let i = (y * G + x) * 4
    let r = Int(g[i]), gg = Int(g[i + 1]), b = Int(g[i + 2]), al = Int(g[i + 3])
    return al > 200 && r > 170 && gg > 80 && gg < 150 && b < 110
}
func opaque(_ g: [UInt8], _ x: Int, _ y: Int) -> Bool { g[(y * G + x) * 4 + 3] > 0 }

struct Box { var x0 = G, y0 = G, x1 = -1, y1 = -1
    mutating func add(_ x: Int, _ y: Int) { x0 = min(x0, x); y0 = min(y0, y); x1 = max(x1, x); y1 = max(y1, y) }
    func has(_ x: Int, _ y: Int, _ pad: Int) -> Bool { x >= x0 - pad && x <= x1 + pad && y >= y0 - pad && y <= y1 + pad } }

// hand-drawn frames: "= name" then rows of chars (o body, d shade, k eye, . clear)
let HAND_PAL: [Character: [UInt8]] = ["o": [227, 126, 82, 255], "d": [184, 96, 62, 255], "k": [0, 0, 0, 255]]
func handFrames(_ path: String) -> [String: [String]] {
    var out: [String: [String]] = [:], cur: String? = nil
    for line in ((try? String(contentsOfFile: path, encoding: .utf8)) ?? "").split(separator: "\n", omittingEmptySubsequences: false) {
        let l = String(line)
        if l.hasPrefix("#") { continue }
        if l.hasPrefix("= ") { cur = String(l.dropFirst(2)); out[cur!] = []; continue }
        if l.trimmingCharacters(in: .whitespaces).isEmpty { cur = nil; continue }
        if let c = cur { out[c]!.append(l) }
    }
    return out
}
let HAND = handFrames(((a[1] as NSString).deletingLastPathComponent as NSString).appendingPathComponent("hand-drawn.txt"))

func bodyBox(_ g: [UInt8]) -> Box { var b = Box(); for y in 0..<G { for x in 0..<G where isBody(g, x, y) { b.add(x, y) } }; return b }

var am: [String: Any] = [:]
var cells: [[UInt8]] = []
for raw in try! String(contentsOfFile: a[1], encoding: .utf8).split(separator: "\n") {
    let line = raw.trimmingCharacters(in: .whitespaces)
    if line.isEmpty || line.hasPrefix("#") { continue }
    let f = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
    let name = f[0], gif = f[1]
    var idx: [Int] = []
    for part in f[2].split(separator: ",") {      // "3", "3-8"
        let r = part.split(separator: "-").compactMap { Int($0) }
        idx += r.count == 2 ? Array(r[0]...r[1]) : r
    }
    var ms = 0, loop = false, track = false, still = false, air = false, pad = 99
    for t in f.dropFirst(3) {
        if let n = Int(t) { ms = n } else if t == "loop" { loop = true } else if t == "track" { track = true } else if t == "still" { still = true } else if t == "air" { air = true }
        else if t.hasPrefix("pad=") { pad = Int(t.dropFirst(4)) ?? 99 }
    }
    if gif == "hand" {   // our own drawings: centre, feet on the bottom row
        var myCells: [Int] = []
        for fname in f[2].split(separator: ",").map(String.init) {
            guard let rows = HAND[fname] else { fatalError("hand-drawn.txt has no frame \(fname)") }
            let w = rows.map { $0.count }.max() ?? 0, ox = (CW - w) / 2, oy = CH - rows.count
            var c = [UInt8](repeating: 0, count: CW * CH * 4)
            for (y, r) in rows.enumerated() { for (x, ch) in r.enumerated() { if let px = HAND_PAL[ch] {
                let o = ((oy + y) * CW + ox + x) * 4; for k in 0..<4 { c[o + k] = px[k] } } } }
            myCells.append(cells.count); cells.append(c)
        }
        var ms = 0, loop = false
        for t in f.dropFirst(3) { if let n = Int(t) { ms = n } else if t == "loop" { loop = true } }
        am[name] = ["cells": myCells, "ms": ms, "loop": loop, "source": "hand-drawn: " + f[2]]
        continue
    }
    var frames = gridFrames((a[2] as NSString).appendingPathComponent(gif), idx)
    if air {   // remove the floor: greyish pixels from the feet row down (Clawd has no grey of his own there)
        frames = frames.map { g0 in
            var g = g0
            var feet = -1
            for y in 0..<G { for x in 0..<G where isBody(g, x, y) { feet = max(feet, y) } }
            if feet < 0 { return g }
            for y in max(0, feet - 1)..<G { for x in 0..<G where opaque(g, x, y) && !isBody(g, x, y) {
                let i = (y * G + x) * 4
                let r = Int(g[i]), gg = Int(g[i + 1]), b = Int(g[i + 2])
                if abs(r - gg) < 40 && abs(gg - b) < 40 || y > feet { g[i] = 0; g[i + 1] = 0; g[i + 2] = 0; g[i + 3] = 0 }
            } }
            return g
        }
    }
    var union = Box()
    for g in frames { let b = bodyBox(g); if b.x1 >= 0 { union.add(b.x0, b.y0); union.add(b.x1, b.y1) } }
    // bottom: lowest kept opaque pixel across the animation
    var bottom = -1
    for g in frames { let bb = track ? bodyBox(g) : union
        for y in 0..<G { for x in 0..<G where opaque(g, x, y) && bb.has(x, y, pad) { bottom = max(bottom, y) } } }
    var myCells: [Int] = []
    for g in frames {
        let bb = track ? bodyBox(g) : union
        if still { bottom = -1; for y in 0..<G { for x in 0..<G where opaque(g, x, y) && bb.has(x, y, pad) { bottom = max(bottom, y) } } }
        let cx = (bb.x0 + bb.x1 + 1) / 2
        let dx = CW / 2 - cx, dy = (CH - 1) - bottom
        var c = [UInt8](repeating: 0, count: CW * CH * 4)
        for y in 0..<G { for x in 0..<G where bb.has(x, y, pad) {
            let tx = x + dx, ty = y + dy
            guard tx >= 0, tx < CW, ty >= 0, ty < CH else { continue }
            let i = (y * G + x) * 4, o = (ty * CW + tx) * 4
            for k in 0..<4 { c[o + k] = g[i + k] }
        } }
        var bodyPx = 0
        for y in 0..<CH { for x in 0..<CW { let o = (y * CW + x) * 4
            if c[o + 3] > 200 && c[o] > 170 && c[o + 1] > 80 && c[o + 1] < 150 && c[o + 2] < 110 { bodyPx += 1 } } }
        if bodyPx < 60 { print("  warn: \(name) frame has only \(bodyPx) body px (Clawd mostly off the cell)") }
        myCells.append(cells.count); cells.append(c)
    }
    am[name] = ["cells": myCells, "ms": ms, "loop": loop, "source": "\(gif) \(f[2])"]
}

let W = CW * cells.count
let out = CGContext(data: nil, width: W, height: CH, bitsPerComponent: 8, bytesPerRow: W * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let q = out.data!.assumingMemoryBound(to: UInt8.self)
for (n, c) in cells.enumerated() { for y in 0..<CH { for x in 0..<CW {
    let i = (y * CW + x) * 4, o = (y * W + n * CW + x) * 4
    for k in 0..<4 { q[o + k] = c[i + k] }
} } }
let dir = a[3]
try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
try! NSBitmapImageRep(cgImage: out.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: (dir as NSString).appendingPathComponent("atlas.png")))
let json: [String: Any] = ["cellW": CW, "cellH": CH, "count": cells.count, "anims": am]
try! JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
    .write(to: URL(fileURLWithPath: (dir as NSString).appendingPathComponent("anims.json")))
print("atlas: \(am.count) animations, \(cells.count) cells of \(CW)x\(CH) -> \(dir)")
