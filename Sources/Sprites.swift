// Buddy — Sprites.swift
// The art is data.
//  - Clawd's animations come from Resources/atlas.png + anims.json, made by tools/make-atlas from
//    the frames picked in assets/atlas.spec (Clawd 400 by 风花叶, CC BY 4.0 — see CREDITS.md).
//  - What the pack doesn't have is hand-drawn below, one char = one art pixel: the parachute
//    canopy, the hang glider and the little laptop. The jetpack's thrust lines and the flight trail
//    are drawn in code (Buddy.swift).

import AppKit

let PIXEL: CGFloat = 2                    // points per art pixel: crisp (2 px at 1x, 4 px on Retina)
let CHUTE_ROWS = 12                       // art rows above the cell (room for the parachute)
let FOOT_ROWS = 9                         // art rows below the feet (room for the jetpack's thrust lines)

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let PALETTE: [Character: NSColor] = [
    "r": rgb(0xF2782C),   // chute orange
    "c": rgb(0xF7E8D4),   // chute cream
    "s": rgb(0x9A7A66),   // chute strings
    "g": rgb(0x6E6A72),   // jetpack metal, dark
    "G": rgb(0xA9A6AE),   // jetpack metal, light
    "n": rgb(0x3C3940),   // nozzle
    "y": rgb(0xFFE07A),   // thrust, hottest
    "f": rgb(0xFF8A3D),   // thrust
    "b": rgb(0x6FA8DC),   // laptop screen glow
    "B": rgb(0xBFE0FF),   // laptop screen, bright
    "o": rgb(0xEA9164),   // Clawd orange (from the atlas)
    "d": rgb(0xC9714A),   // Clawd orange, shade
    "k": rgb(0x1E1A1A),   // pupil
    "w": rgb(0xFFFFFF),   // glint
    "R": rgb(0x8E8A92),   // rocket tube
    "T": rgb(0xC4C1C8),   // rocket tube, lit side
    "N": rgb(0x55525A),   // rocket tube, dark side / cap
    "m": rgb(0x8A8790),   // smoke and dust
    "P": rgb(0xD9643F),   // canopy orange
    "Q": rgb(0xF0D9B5),   // canopy cream
    "S": rgb(0xA84A2E),   // canopy hem, orange
    "U": rgb(0xCDB693),   // canopy hem, cream
    "e": rgb(0x6FA8DC),   // sleepy Zs
]

// Zs that float up off him while he sleeps: small, then bigger.
let ZEDS: [[String]] = [
    ["eeee", "..e.", ".e..", "eeee"],                    // (3 px is too small: it reads as an I)
    ["eeeee", "...e.", "..e..", ".e...", "eeeee"],
    ["eeeeee", "....e.", "...e..", "..e...", ".e....", "eeeeee"],
]

// The parachute canopy, 22 wide. Strings are drawn from its ends to Clawd's raised hands.
// Parachute canopy (18 Dec, copied from a recording of the Claude app at 10x): a 32x11 dome,
// stripes narrowing to the top, a darker hem. Four strings run from the hem to his raised hands.
let CHUTE: [String] = [
    "........PPQQQQPPPPQQQQPP........",
    "......PPPPQQQQPPPPQQQQPPPP......",
    "....PPPPPQQQQQPPPPQQQQQPPPPP....",
    "...PPPPPPQQQQQPPPPQQQQQPPPPPP...",
    "..PPPPPPPQQQQQPPPPQQQQQPPPPPPP..",
    ".PPPPPPPQQQQQPPPPPPQQQQQPPPPPPP.",
    "PPPPPPPPQQQQQPPPPPPQQQQQPPPPPPPP",
    "PPPPPPPPQQQQQPPPPPPQQQQQPPPPPPPP",
    "PPPPPPPQQQQQQPPPPPPQQQQQQPPPPPPP",
    "PPPPPPPQQQQQQPPPPPPQQQQQQPPPPPPP",
    "SSSSSSSUUUUUUSSSSSSUUUUUUSSSSSSS",
]

// Hang glider (round 4): a flat striped wing he hangs under by his raised hands, 30 wide.
// Banking is done when drawing (each column nudged up/down), so it stays on the pixel grid.
let GLIDER: [String] = [
    "............rrrrrr............",
    "........rrrrccccccrrrr........",
    "....rrrrccccrrrrrrccccrrrr....",
    "..rrccccrrrr......rrrrccccrr..",
    "rrcc......................ccrr",
]

// Glide suit (18 Dec, from a screen recording of the Claude app's Clawd): front view, flying goggles,
// legs splayed. The striped wings are drawn per column so they can unfold and bank. Rows 16-33 of the cell.
let GLIDE_TOP = 16
let GLIDE_BODY: [String] = [
    ".............oooooooooooooooooo.............",
    ".............oooooooooooooooooo.............",
    ".............oggggggooooggggggo.............",
    ".............ogwkkwggggggwkkwgo.............",
    ".............ogwkkwgoooogwkkwgo.............",
    ".............oggggggooooggggggo.............",
    ".............oooooooooooooooooo.............",
    ".............oooooooooooooooooo.............",
    ".............oooooooooooooooooo.............",
    ".............oooooooooooooooooo.............",
    ".............dddddddddddddddddd.............",
    "..............oooooooooooooooo..............",
    "...............oooooooooooooo...............",
    "...............oooooo..oooooo...............",
    "..............ooooo......ooooo..............",
    ".............ooooo........ooooo.............",
    "............ooooo..........ooooo............",
    "...........oooo..............oooo...........",
]

// Glide touchdown squashes (18 Dec, from the reference recording at 8x), cell rows 22-33: first wide, folded
// wingtips cream at the corners and grey dust at the feet; then narrower as the dust flies out.
let SQUASH_TOP = 22
let SQUASH_WIDE: [String] = [
    "............................................",
    ".......oooooooooooooooooooooooooooooo.......",
    ".......oooooooooooooooooooooooooooooo.......",
    "........ooccoooookkoooooookkooooccoo........",
    ".........occoooookkoooooookkoooocco.........",
    "..........oooooooooooooooooooooooo..........",
    "...........oooooooooooooooooooooo...........",
    "...........oooooooooooooooooooooo...........",
    "...........oooooooooooooooooooooo...........",
    "..........mmmmoo..oo....oo..oommmm..........",
    "..........mmmmoo..oo....oo..oommmm..........",
    "..........mmmmoo..oo....oo..oommmm..........",
]
let SQUASH_NARROW: [String] = [
    "............ooooooooooooooooooooo...........",
    "............ooooooooooooooooooooo...........",
    "............coooooooooooooooooooc...........",
    "............cooookkoooooookkooooc...........",
    "............oooookkoooooookkooooo...........",
    "............ooooooooooooooooooooo...........",
    "............ooooooooooooooooooooo...........",
    ".............ooooooooooooooooooo............",
    ".............ooooooooooooooooooo............",
    "..............oo..oo.....oo..oo.............",
    "..............oo..oo.....oo..oo.............",
    "..............oo..oo.....oo..oo.............",
]

// The tiny laptop he types at (round 4): a few grey pixels, a thin lid stroke leaning away from him.
// Light grey so it reads on dark apps. Drawn on the side he faces (this is the version for facing
// left: the keys at the right end, under his hand). Stages: 0 closed, 1 lid swinging, 2 open,
// 3 lid held up as he pulls it out.
let LAPTOP: [[String]] = [
    [".......",
     ".......",
     ".......",
     ".GGGGGG",
     ".gggggg"],
    [".......",
     ".......",
     "GGG....",
     "...GG..",
     "...gggg"],
    ["G......",
     ".G.....",
     "..G....",
     "...G...",
     "...gggg"],
    ["......G",
     "......G",
     "......G",
     ".....GG",
     "......."],
]
struct AnimInfo { let cells: [Int]; let ms: Int; let loop: Bool }

final class Atlas {
    let image: CGImage?
    let cellW: Int, cellH: Int
    let anims: [String: AnimInfo]
    private var masks: [[Bool]] = []           // per cell: opaque pixels (row 0 = top)
    var hands: (Int, Int, Int) = (12, 31, 12)    // left x, right x, top y of the raised hands (fall frame)

    init(dir: String) {
        let img = NSImage(contentsOfFile: (dir as NSString).appendingPathComponent("atlas.png"))?
            .cgImage(forProposedRect: nil, context: nil, hints: nil)
        var w = 44, h = 34, an: [String: AnimInfo] = [:]
        if let d = try? Data(contentsOf: URL(fileURLWithPath: (dir as NSString).appendingPathComponent("anims.json"))),
           let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            w = j["cellW"] as? Int ?? w; h = j["cellH"] as? Int ?? h
            for (k, v) in (j["anims"] as? [String: [String: Any]]) ?? [:] {
                an[k] = AnimInfo(cells: v["cells"] as? [Int] ?? [], ms: v["ms"] as? Int ?? 0, loop: v["loop"] as? Bool ?? false)
            }
        }
        image = (img != nil && !an.isEmpty) ? img : nil
        cellW = w; cellH = h; anims = an
        if let im = image { buildMasks(im) }
        if image != nil, let c = an["fall"]?.cells.first { hands = findHands(cell: c) }
    }

    func cell(_ n: Int) -> CGImage? {
        image?.cropping(to: CGRect(x: n * cellW, y: 0, width: cellW, height: cellH))
    }

    private func buildMasks(_ im: CGImage) {
        let W = im.width, H = im.height
        let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(im, in: CGRect(x: 0, y: 0, width: W, height: H))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        let n = W / cellW
        masks = (0..<n).map { c in
            var m = [Bool](repeating: false, count: cellW * cellH)
            for y in 0..<cellH { for x in 0..<cellW { m[y * cellW + x] = p[(y * W + c * cellW + x) * 4 + 3] > 40 } }
            return m
        }
    }

    // Is (x, y) — art px, row 0 = top of the cell — on an opaque pixel, give or take `slack`?
    func opaque(cell n: Int, x: Int, y: Int, slack: Int = 1) -> Bool {
        guard n >= 0, n < masks.count else { return false }
        for dy in -slack...slack { for dx in -slack...slack {
            let xx = x + dx, yy = y + dy
            if xx >= 0, xx < cellW, yy >= 0, yy < cellH, masks[n][yy * cellW + xx] { return true }
        } }
        return false
    }

    // His head's top row and its left/right ends (art px, row 0 = top of the cell).
    func top(cell n: Int) -> (y: Int, x0: Int, x1: Int)? {
        guard n >= 0, n < masks.count else { return nil }
        for y in 0..<cellH {
            let xs = (0..<cellW).filter { masks[n][y * cellW + $0] }
            if let l = xs.first, let r = xs.last { return (y, l, r) }
        }
        return nil
    }

    private func findHands(cell n: Int) -> (Int, Int, Int) {
        guard n < masks.count, let c = cell(n) else { return hands }
        let ctx = CGContext(data: nil, width: cellW, height: cellH, bitsPerComponent: 8, bytesPerRow: cellW * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(c, in: CGRect(x: 0, y: 0, width: cellW, height: cellH))
        let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<cellH {
            var xs: [Int] = []
            for x in 0..<cellW { let i = (y * cellW + x) * 4; if p[i + 3] > 200 && p[i] > 170 && p[i + 2] < 120 { xs.append(x) } }
            if let l = xs.min(), let r = xs.max() { return (l, r, y) }
        }
        return hands
    }
}

// Menu bar icon: Clawd's idle cell, small.
func menuIcon(_ atlas: Atlas) -> NSImage {
    let img = NSImage(size: NSSize(width: 20, height: 16))
    img.lockFocus()
    NSGraphicsContext.current?.imageInterpolation = .none
    if let n = atlas.anims["idle"]?.cells.first, let c = atlas.cell(n),
       let crop = c.cropping(to: CGRect(x: (atlas.cellW - 20) / 2, y: atlas.cellH - 14, width: 20, height: 14)) {
        NSImage(cgImage: crop, size: NSSize(width: 20, height: 14)).draw(in: NSRect(x: 0, y: 1, width: 20, height: 14))
    }
    img.unlockFocus()
    return img
}
