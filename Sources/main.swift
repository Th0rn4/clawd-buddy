// Buddy — a tiny Clawd who lives on your Mac.
//
//   Buddy.app/Contents/MacOS/Buddy                     run (the launch agent does this)
//   Buddy.app/Contents/MacOS/Buddy --ask-accessibility  show the macOS prompt once, then exit
//
// Env: BUDDY_CAPTURE=1 (visible to screen capture, for tests), BUDDY_SPRITES=<dir> (atlas override).
import AppKit
import ApplicationServices

if CommandLine.arguments.contains("--ask-accessibility") {
    let opt = kAXTrustedCheckOptionPrompt.takeUnretainedValue()
    print("accessibility trusted:", AXIsProcessTrustedWithOptions([opt: true] as CFDictionary))
    exit(0)
}

let sprites = ProcessInfo.processInfo.environment["BUDDY_SPRITES"] ?? (Bundle.main.resourcePath ?? ".")
let app = NSApplication.shared
app.setActivationPolicy(.accessory)          // no Dock icon, never takes focus
let buddy = Buddy(spritesDir: sprites)
app.run()
