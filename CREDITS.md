# Credits

**Clawd animation frames:** *Clawd 400* by 风花叶 (khiqwq), https://github.com/khiqwq/clawd-400
Licence: CC BY 4.0 (the artwork in its `gifs/` folder, per its NOTICE.md and LICENSE-ART), checked at
commit a06aef40b8e15a1049c6c94052c51922a5bdefa4.

Changes: the frames listed in `assets/atlas.spec` were downsampled to their native 40×40 pixel grid
(nearest-neighbour), re-centred into cells and packed into `assets/sprites/atlas.png` by
`tools/make-atlas.swift`. The parachute, glide suit, rockets, landing squashes and trails are drawn in
code (`Sources/Sprites.swift`, `Sources/Buddy.swift`), released under the MIT licence with the rest of the code.

**Clawd** is the mascot of Claude Code. "Claude", "Claude Code" and the Clawd character belong to
Anthropic. Buddy is an unofficial, free fan project. Anthropic is not affiliated with it and has not
endorsed it.
