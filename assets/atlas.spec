# Buddy's animation library, picked from Clawd 400 (assets/vendor/clawd-400/gifs, CC BY 4.0 — see
# CREDITS.md). One line per animation:
#   name        source gif                  frames      ms   flags
# frames: 0-based, "3,5" or "3-8". Flags: loop | track (re-centre each frame: for walks/skips) |
# pad=N (keep only pixels within N art px of Clawd: drops captions, numbers, far confetti).
# Hand-drawn in Sources/Sprites.swift (the pack has none): parachute canopy, jetpack + flame.
# Generated at runtime: tumble (idle rotated in 90° steps, crisp).

# --- basics ---
idle        026_walk_in.gif             11
blink       026_walk_in.gif             16          140
wave        026_walk_in.gif             12,11,12    260
walk        026_walk_in.gif             5-10        110  loop track
look_r      040_turn_around.gif         1
look_back   040_turn_around.gif         3
look_l      040_turn_around.gif         5
turn        040_turn_around.gif         0-5         200

# --- rest ---
sit         109_emo_yawn.gif            0
yawn        109_emo_yawn.gif            2-7         260  pad=1
sleep       hand                        sleep                    0     # hand-drawn (hand-drawn.txt), still; the Zs are drawn in code
wake        109_emo_yawn.gif            20-22       260
stretch_up  031_stretch_tall.gif        0-8         160
meditate    073_emo_meditate.gif        0-15        160  loop
armchair    025_armchair_arrive.gif     6-9         260
daydream    071_emo_daydream.gif        0-17        200  loop

# --- busy (Claude is working) ---
think       019_desk_think.gif          0-15        150  loop
idea        036_idea_bulb.gif           0-11        160  loop
coffee      020_desk_coffee.gif         0-7         180  loop
duck        184_dev_rubber_duck.gif     0-22        150  loop

# --- little joys ---
tea         035_tea_sip.gif             0-9         200
donut       115_life_donut_toss.gif     0-11        130
read        022_read_glasses.gif        0-8         220  loop
doze        023_read_doze.gif           2-9         300  loop
music       007_vibe_nod.gif            0-7         150  loop
bubbles     032_bubble_wand.gif         0-11        150
yoyo        165_life_yoyo.gif           0-15        110
sneeze      105_emo_sneeze.gif          0-16        110  pad=2
hiccup      106_emo_hiccup.gif          0-11        140  pad=2

# --- celebrate / react ---
celebrate   056_emo_victory_dance.gif   0-9         120  pad=4
joy         054_emo_joy_burst.gif       0-15        100
bounce      057_emo_hyper_bounce.gif    0-15        90
skip        055_emo_happy_skip.gif      4-11        110  track
thumbs_up   062_emo_thumbs_up.gif       0-10        110  pad=2
giggle      065_emo_giggle.gif          0-7         140  pad=1
laugh       066_emo_laugh_roll.gif      0-17        100  pad=1

# --- motion ---
fall        030_space_drop.gif          2,3         120  loop still air
air         030_space_drop.gif          1           0    air
crouch      094_emo_shock_jump.gif      9           160
stretch     094_emo_shock_jump.gif      3           160  air
startled    094_emo_shock_jump.gif      4-6         140  air
dizzy       100_emo_dizzy.gif           0-11        110  loop
held        257_sport_jumping_jacks.gif 0,2,4,6     120  loop pad=1 still air
cheer_up    257_sport_jumping_jacks.gif 2           0    pad=1 still
