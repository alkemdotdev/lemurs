# Kung Fu takes the stairs on the first pixel past the edge

**TL;DR** For a permitted walk from X = 81 px toward the left stairs, the US cartridge moves Thomas to X = 80 px and enters the stairs only if the walk requested 2 px.

The first pixel reaches the edge. A second attempt sets a direction
code in `$05` and leaves Thomas in place. At the other end of the hall
the code points away from the stairs, so the game keeps the same mode.
The table uses world coordinates before reflecting rightward floors.

| Stairs | Start | Request | End | Take stairs? |
| --- | ---: | --- | ---: | --- |
| Left | 81 px | Left 1 px | 80 px | No |
| Left | 81 px | Left 2 px | 80 px | Yes |
| Right | 1,711 px | Right 2 px | 1,712 px | Yes |
| Right | 16 px | Left 2 px | 16 px | No |

## Follow the camera from the middle of the hall

While Thomas stays at screen center, the background scroll accounts
for the entire move. At either scroll limit Thomas can walk another
112 px on screen. The world coordinate is scroll plus 128 px minus
the signed offset in `$64`. Scroll uses `$12` for the low byte and
`$65` for the high byte. World X uses `$D4` and `$E5`.

| Stairs | Left scroll limit | Right scroll limit |
| --- | ---: | ---: |
| Left | 64 px | 1,536 px |
| Right | 0 px | 1,472 px |

The [camera model](../Physics/Camera.lean) reflects rightward floors
so that both stair edges lie at X = 80 px. The game checks its
direction code against the floor direction in `$0372`.

## Check the US instructions

Run the [local cartridge check](README.md#check-the-actual-cartridge-instructions).
The [Lean proof](Pixel.lean.inc) uses the shared NES CPU. Both endpoints
of each range below are included.

| CPU range | What the proof checks |
| --- | --- |
| `$A815–$A824` | `Pixel.world_exact` proves a one-pixel increase or decrease for all 16-bit coordinates, including wrap. |
| `$A797–$A824`, tables at `$9B6E–$9B7F` | `Pixel.pixel_exact` checks the camera choice, edge test and writes up to the return instruction. |
| `$A6E3–$A6F5` and `$A797–$A825` | `Pixel.loop_exact` checks the calls, stack writes, returns and counter for any nonzero byte count. `Pixel.camera_exact` checks the resulting scroll, offset, world X and stair decision. |
| From `$A696` through the stair check | `Pixel.walk_to_stairs` joins the six-slot decision, fractional carry, calls and mode change. It stops at `$A708` on a match and `$A716` otherwise. |

The joined result assumes ordinary RAM, a running CPU without interrupts,
a saved direction that passes the six-slot gate, current measurements for
occupied slots, and player and actor positions below 32,768 px.
The starting camera must be legal for the floor and agree with world X.
The offset can be nonzero only at a scroll limit, with its sign pointing
toward that end. The stack pointer is unrestricted.

The instruction blocks use separate read windows from the same image.
Each passes its resulting machine state to the next. The proof ends before
the stair animation or subsequent gameplay. It does not establish which
states are reachable from power-on or how long a frame takes.
