# Punch-Out!! · How the game decides a fight

**TL;DR** One random byte per picture sets Mike Tyson’s waits, and his fastest schedule up to the first knockdown comes up in 121 of 32,768 tries.

A *picture* is one NTSC video frame. A *clock frame* is a picture on which the
fight clock runs. Healths are points, and both boxers start with 96 points.

Each rule below is a small [Lean model](Mechanics/). A checker runs the real
routine on the [shared 6502](../../../Hardware/MOS6502/README.md) and compares
the two. [What we checked](#what-we-checked) separates proof, test and reading.

## Ask the models without a cartridge

```sh
echo '{"version":1,"check":"rise","fall":1,"macHealth":96,"luck":2}' | lake exe punchout-model
echo '{"version":1,"check":"rise","fall":1,"macHealth":95,"luck":2}' | lake exe punchout-model
```

Mike Tyson rises with 56 points in the first example and with 88 points in
the second. Little Mac lost 1 point in between.

## What happens in each picture

```mermaid
flowchart LR
    A[New random byte] --> B[Clock and health bars] --> C[Read the controller]
    C --> D[Timed events, such as 1:30] --> E[Choose and step the opponent's script]
    E --> F[Move the opponent] --> G[Move Little Mac] --> H[Resolve the punch]
```

The random byte comes before the controller. It therefore uses the buttons
of the picture before. The punch comes last, after the stun timer counts.

## Your buttons feed the random byte

The program keeps a picture counter at `$1E` and a button sum at `$19`. Each
picture does three things, all modulo 256.

1. Add 1 to the counter.
2. Add a number for each button held on the last picture to the sum.
3. Reorder the bits of both and add them. The result goes to `$18`.

| Button | Right | Left | Down | Up | Start | Select | B | A |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Adds to the sum | 1 | 128 | 2 | 32 | 4 | 64 | 8 | 16 |

The [model](Mechanics/Luck.lean) gives the order of the bits.

- **Release every button** and the byte repeats after 256 pictures. It takes
  each of its 256 values once.
- **Choose the buttons** and you choose the byte. Some button byte gives any
  value on the next picture. It may need Left and Right together.
- **Hold a button** and the sum keeps moving, so the length of each press
  matters too.

A chance test compares some low bits of the byte with a level. Level 5 of 16
passes on exactly 80 of 256 bytes. A delay coin reads bit 1 alone. The
[TASVideos strategy page](https://tasvideos.org/GameResources/NES/MikeTysonsPunchout/MikeTysonStrats)
says an odd byte gives the short delay. The Tyson fights of
[4226M](https://tasvideos.org/4226M), cycle-perfect’s run and danielx’s run
throw 42 such coins. All 42 gave the short delay, and 19 of the bytes are
even. Bit 1 predicts every one.

## Mike Tyson’s schedule

An opponent’s script lists acts, waits, coins and jumps. It counts only while
he stands ready. This [interpreter](Mechanics/Pattern.lean) runs all 14
opponents.

![Mike Tyson’s six uppercuts before 1:30 form a loop. After the second uppercut he returns to the first with 5 in 16. The wait after the sixth is 3, 34, 130 or 161 pictures.](Mechanics/tyson-pattern.svg)

At 1:30, clock frame 1,810, a timed event asks for the second script and
raises the damage of a follow-up punch from 1 point to 2 points. He changes
over the next time he stands ready. In all three recordings that is clock frame 1,860.

| From 1:30 on | Shortest wait | Other waits | Next punch |
| --- | ---: | --- | --- |
| 1. Hook at the right side | 17 pictures (1/2) | 25 pictures | 2 |
| 2. Hook at the left side | 13 pictures (1/2) | 21 pictures | 1 (1/4) or 3 (3/4) |
| 3. Hook at the left side | 8 pictures | None | 4 |
| 4. Hook at the left side | 26 pictures (1/4) | 34, 48 or 56 pictures | 5 |
| 5. Hook at the right side | 15 pictures | None | 6 |
| 6. Hook at the right side | 4 pictures | None | 1 |

### The odds of the fastest schedule

Take the plan of 4226M. Little Mac takes 10 points after each uppercut and
5 points after each hook. Assume that every random byte is uniform and
independent of the others.

| Part of the fight | Punches | Shortest total wait | Median | Odds of the shortest |
| --- | ---: | ---: | ---: | ---: |
| Up to the first knockdown, 96 points | 10 uppercuts | 82 pictures | 187 pictures | 121/32,768 |
| Up to the second knockdown, 56 points | 6 uppercuts | 45 pictures | 77 pictures | 11/128 |
| The last 30 points after 1:30 | 6 hooks | 68 pictures | 95 pictures | 3/256 |

![Mike Tyson’s total wait before his first knockdown. The shortest is 82 pictures with 0.369 percent and the median is 187 pictures.](Mechanics/tyson-waits.svg)

All three together come up in 3,993 of 2³⁰ tries, about 1 in 268,908. In the
first part the median play waits 105 pictures longer than the best one, which
is 5.22s on the fight clock.

TASVideos gives 1/256 and 1/16 for the first two parts. It counts 8 and 4
even coins. The scripts hold 7 and 3 coins, plus tests that pass with 11 in
16. There are two such tests in the first part and one in the second.

### Two coins in a row are not independent

After the sixth uppercut the script throws two coins on consecutive pictures.
If your buttons stay the same, the sum does too and only the counter moves.
Both coins are then short for 24,576 of the 65,536 states, or 3/8 and not
1/4. That raises the first part to 363/65,536.

We also pressed 512 random button sequences from all 65,536 starting states.
On average 341 of 65,536 starts were fastest. For 170 of the 512 sequences no
start was. Your buttons can rule out the best schedule before the bell.

## The second punch of a stun has one best picture

Dodge an uppercut and Tyson is stunned. The stun timer starts at 192 or 255
pictures. The first punch resets it to 32 pictures. It also allows one
follow-up, which ends the stun.

```mermaid
stateDiagram-v2
    [*] --> Ready
    Ready --> Uppercut: script
    Uppercut --> Open: Mac dodges, timer 192 or 255
    Open --> Combo: first punch, 5 points, timer 32
    Combo --> Ready: follow-up while the timer runs, 1 point
    Combo --> Ready: follow-up as the timer reaches 0, 5 points
    Open --> Ready: timer reaches 0
```

A follow-up takes a fixed amount while the timer runs. Once the timer is 0
the game uses the punch’s own strength of 5 again. Tyson recovers on the next
picture, so only one picture gives 5 points.

![Presses on pictures 156 through 163 take 1 point, a press on picture 164 takes 5 points and later presses miss.](Mechanics/stun-window.svg)

The [ratnes notes](https://github.com/mikolalysenko/ratnes/blob/main/games/punchout/README.md)
report the same one-picture rule. We measured it from one starting state,
with both punches aimed at the face. After a follow-up of 1 point we pressed
a third punch on each picture from 160 through 214. None of them landed.

## When an opponent gets up

Each fall reads a row of eight entries. The first is a condition on Little
Mac’s health. If it holds, the second entry is the result. Otherwise the
random byte picks one of the other six. Two of those come up 2 times in 8.

**Mike Tyson rises with 56 points and then 40 points if Little Mac has all 96
points.** No random byte changes that. After a single lost point he rises
with 72 to 88 points and then with 64 to 80 points.

| Count Tyson rises on | 2 | 3 | 4 | 5 | 6 | 8 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Little Mac at 96 points | 1/8 | 1/4 | 1/4 | 1/8 | 1/8 | 1/8 |
| Little Mac below 96 points | Never | 1/4 | 1/4 | 1/4 | Never | 1/4 |

The second row differs because the health and the count share two bits of one
byte. The count costs real time. The fight clock stands still.

## All 14 fights in round 1

| Opponent | 1:00 on clock frame | Opening wait | First fall, health | Second fall, health |
| --- | ---: | ---: | --- | --- |
| Glass Joe | 1,207 | No attack | 96 on 1 at full health before 1:00, else 80 | 96 on 1 at full health, else 48 |
| Von Kaiser | 1,207 | 1 picture | 48 on 1 at full health, else 64 (4/8), 72 (4/8) | 16 at full health, else 40 (4/8), 48 (4/8) |
| Piston Honda | 1,207 | 65 pictures | 96 on 1 at full health, else 56 (4/8), 64 (4/8) | 48 (3/8), 56 (5/8) |
| Don Flamenco | 1,207 | 17 pictures | 16 at full health before 1:00, else 72 (2/8), 80 (2/8), 88 (4/8) | stays down at full health before 1:00, else 64 (2/8), 72 (2/8), 80 (4/8) |
| King Hippo | 1,207 | Guards after 1 picture | Stays down | None |
| Great Tiger | 1,207 | 121 pictures | 96 on 1 at full health before 1:00, else 80 (2/8), 88 (6/8) | 96 on 1 at full health before 1:00, else 72 (2/8), 80 (6/8) |
| Bald Bull | 1,408 | 1 picture | 88 | 72 (2/8), 80 (6/8) |
| Piston Honda II | 1,207 | 193 pictures | 56 (4/8), 64 (4/8) | 96 on 1 at full health, else 48 (3/8), 56 (5/8) |
| Soda Popinski | 1,006 | 17 pictures | 88 | 80 |
| Bald Bull II | 1,207 | 1 picture | 88 on 9 | 64 on 9 |
| Don Flamenco II | 1,006 | 17 pictures | 64 (1/8), 72 (3/8), 80 (4/8) | 56 at full health, else 40 (1/8), 72 (3/8), 80 (4/8) |
| Mr. Sandman | 1,611 | 64 pictures | 88 | 64 (6/8), 80 (2/8) |
| Super Macho Man | 1,408 | 33 pictures | 56 at full health, else 80 | 48 at full health, else 72 |
| Mike Tyson | 1,207 | 65 pictures | 56 at full health, else 72 (2/8), 80 (2/8), 88 (4/8) | 40 at full health, else 64 (2/8), 72 (2/8), 80 (4/8) |

“48 on 1” means that he rises with 48 points on a count of 1. “Full health”
is Little Mac at 96 points. A choice in brackets is luck. No opponent leaves
his first wait to luck. Glass Joe’s opening script never attacks. A timed
event replaces it at 0:40.

The program divides a second into 25,600 parts and adds the fight’s rate on
each clock frame. Second *n* starts on clock frame ⌈25,600 *n* / rate⌉. The
rates are in [fights.csv](Mechanics/fights.csv), with the later rounds. The
time drawn after a win ends in .00, .25, .48, .61, .82, .97 or .99.

[mechanics.json](Mechanics/mechanics.json) holds both graphs, the odds, the
clock and the falls for other programs to read.

## What we checked

**Proved about the models.** The clock formula, the exact odds of a chance
test, a coin and an eight-way choice, the period of the random byte, both
Tyson graphs, the three odds above and the two fixed falls. The
[theorems](Mechanics/Tyson.lean) say nothing about the cartridge by themselves.

**Tested against the cartridge.** Use your own [USA Rev 1 image](cartridge.json).

```sh
lake build nes-punchout-mechanics
LEAN_NUM_THREADS=8 .lake/build/bin/nes-punchout-mechanics "$ROM"
```

| Routine | Cases that agree | Inputs |
| --- | ---: | --- |
| Random byte, `$85E9` | 196,608 | Counter × sum, sum × buttons, and 65,536 mixed samples |
| Chance, `$AEAB` and 3 more | 262,144 | Every level and every byte |
| Clock, `$8759` | 22,925 | Every clock frame to 2:59 at all 6 rates |
| Script choice, `$B10A` | 391,168 | Every flag and request while ready, and a sample of other acts |
| Scripts, `$B196` | 142,576 | Every entry of every script of 14 fights, with every byte |
| Getting up, `$B2EB` | 1,345,536 | 14 fights, 4 healths, 3 acts, every byte |
| Damage, `$81B2` | 261,120 | 17 strengths, every guard, 5 stun states |

The checker then changes one program byte for each routine. All 7 checks
notice. It stops at the first difference and prints the inputs.

With a dump of work RAM from Tyson’s bell, `--bell FILE` also plays whole
pictures. It reproduces 59 dumped pictures, except `$1F` and the stack. In 32
fights with other random states the script model called all 849 uppercuts on
the right picture. Little Mac only dodged, and the clock stayed below 1:30.

**Only read.** The order of the routines, the names of the punches and the
link between `$C4` and the count that you see.

**Not modeled.** Star punches, both boxers hitting in one picture, Little
Mac’s own falls, stars and how opponents react to a punch while they stand
ready. Scripts are checked for the first 256 bytes, which is all they use.

## Sources

The [disassembly by nmikstas](https://github.com/nmikstas/mike-tysons-punch-out-disassembly)
gave us names and a map of the routines. The
[cycle-perfect search notes](https://github.com/jfulfo/cycle-perfect/tree/main/punch-out-tyson)
list what each byte does in this fight. We treated both as claims and ran the
cartridge. The [scripts](Mechanics/Tyson.lean) appear here as decoded steps.
