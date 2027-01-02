# Verify a recording and propose a run

**TL;DR** Grade the recording, review its eligibility, then replay it twice to prepare a local change to the game’s run table.

## Verify a Super Mario Bros. Any% movie

Set `SMB1_ROM` and `MOVIE` to your local cartridge and FM2 files. From the
repository root, run the following commands.

```sh
mkdir -p .local/run
cargo lemurs grade nes/smb1 --rom "$SMB1_ROM" --input "$MOVIE" \
  --category any --engine rust --headless > .local/run/grade.json
cargo lemurs verify .local/run/grade.json --rom "$SMB1_ROM" --input "$MOVIE"
```

Use `--json` to read the verification report in a script. The verifier
starts the requested engine from power-on and compares its entire result
with the saved grade. It starts a second process with the platform reference
and checks every observation again, allowing only the engine identities
and comparison mode to differ. If you graded with Lean, both checks use
separate Lean processes. Both checks compare **complete grade receipts**.
To compare the requested state at **each frame**, grade with
`--engine rust --compare-with lean` instead. The per-frame check covers
the observations requested by the grader.

For [Elián’s recording](../Lemurs/NES/Games/SMB1/Baseline.md#replay-evidence)
the clock starts on row 42. Victory occurs on row 3,430. The movie ends on
row 4,090. The second appearance of the ending prompt confirms the finish
on row 4,160. The score is **3,389 frames**, including both endpoints.
A board cannot list the same recording twice. Games such as Super Mario Bros.
that look up a replay by digest alone also set `unique_inputs = true` in
`[replay]`. They require a distinct recording across all categories.

## Review a new recording

Use the [source checklist](../.agents/skills/lemurs-baseline/SKILL.md).
Human review still decides whether the route follows the category rules.
For example, reaching the final axe alone does not establish that a player
avoided arbitrary code execution.

Write your public attribution in `.local/run/review.toml`. This example
uses fictional links. Replace them with the actual sources.

```toml
id = "route-2"
authors = ["Runner"]
date = "2027-01-02"
url = "https://example.org/route-2"
input_url = "https://example.org/route-2.fm2"
input_public = true
eligibility = "Reviewed the start, both controllers and the ending in World 8."

[[sources]]
name = "Author"
url = "https://example.org/route-2"
note = "Confirmed the recording and credited both input tracks."

[[sources]]
name = "Community archive"
url = "https://example.net/results"
note = "Compared the published leaders on the same start-to-victory clock."
```

- Omit both `input_url` and `input_public` for a private recording. Only set
  `input_public = true` after checking that you may share the exact linked
  movie. The CLI checks local bytes. It never downloads a review URL.
- Keep private data and local paths out of review text.
- List at least one source. The category must cover at least two source hosts
  across the existing ledger and the proposal. Check their independence yourself.
- A grade supplies the score. Metadata cannot set it.

## Prepare the change

```sh
cargo lemurs submit .local/run/grade.json --rom "$SMB1_ROM" --input "$MOVIE" \
  --metadata .local/run/review.toml --out .local/run/proposed.json
git diff --no-index Lemurs/NES/Games/SMB1/runs.json .local/run/proposed.json
```

Omit `--out` for a preview. Add `--json` to read `run`, `verification`
and `written`. Submit repeats both replays using the original grade, even
if you already ran verify. It only writes a new file you name. Review the
diff before updating `runs.json` in your game’s pull request. The command
never commits, uploads or changes the leaderboard by itself.

The proposal targets an existing ledger and a timed category with
`score_unit = "frames"`, `unit = "ms"` and `direction = "min"`.
Game-specific evidence such as splits belongs beside the game. The website
checks the stored measurement, input digest, rules and previous leaders in
Git. These checks catch reused or mismatched evidence. Anyone who edits an
entire ledger could invent new evidence. A reviewer must replay the original
files to establish that the grade is genuine.

## Choose the clock

| Clock | Ranked frames | Can the finish follow the last input? |
| --- | --- | --- |
| `elapsed` | Finish − start + 1 | No |
| `movie` | All recorded rows | No |
| `edges` | Finish − start | Only with a declared `max_neutral_frames` |

Every count uses one-based rows. On an edge clock, the grader releases all
controllers after the movie and records the rows it actually used through
confirmation. An extension of 814 frames cannot support a claim about a
later observation. The category maximum bounds the extension.
A closing prompt can confirm an earlier victory for up to 900 frames past
a movie’s end. It cannot move that victory past the last recorded input.

## Use the Rust library

Use `Workspace::verify` to obtain a [verified result](../crates/lemurs-workspace/src/verify.rs).
`Review::from_toml` parses the human review. `Workspace::submission`
returns the [proposed row and complete ledger](../crates/lemurs-workspace/src/submission.rs)
in memory. Use `propose` when your application already holds the previous ledger.
