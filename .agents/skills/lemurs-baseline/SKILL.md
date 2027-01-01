---
name: lemurs-baseline
description: "Seed a game or category, add a leaderboard, find source leaders and verify the strongest starting input."
---

# Find a comparable run

Research a new game, category or question online, even if someone supplies
a recording. Reuse a dated search only for the same question and rules.
Refresh before ranking or publishing. If offline, mark findings provisional
and withhold record claims. A device or tooling test needs no survey.

Match the game, platform, revision, release region, category, setup,
controllers, start, finish, scoring event and clock. Separate human and
tool-assisted runs. Check resets, difficulty, lives and allowed tricks.

| Where to look | What to check |
| --- | --- |
| [TASVideos](https://tasvideos.org/) | Game pages, publications, submissions, judging notes, UserFiles, author links and forum threads. Include pending and superseded work. |
| [toolAssisted.run](https://toolassisted.run/) | Category, timing, verification and original source for imported runs. |
| [Speedrun.com](https://www.speedrun.com/) and game communities | Variables, category rules, verified and pending runs, specialist boards and wikis. |
| [Runs.TAS.Bot](https://runs.tas.bot/runs.html) and console verification projects | Hardware confirmations, verifier credit, input conversion, revision and obsolete runs. |
| Game specialists | Series boards, speedrun wikis, strategy guides, community spreadsheets, forum posts and public discussion archives. Follow referrals to original authors. |
| Emulator and solver projects | GitHub, GitLab, release files, issues, research logs, verification reports and input archives. Check unpublished improvements and the exact event the author timed. |
| Runner channels | Author sites, YouTube, Twitch highlights, Bilibili and Niconico. Read descriptions, check multipart endings and distinguish uploader from runner. |
| Regional archives | Search the native title, local platform name and category terms. Include score boards such as MARP or Twin Galaxies when they cover the game and metric. |

These are starting points. Add sources specific to the game. Keep following
new leads until every relevant source has a recorded outcome. Private
communities require authorized access. Record a gap when access is missing.

1. Search alternate spellings, native titles, platform, category and technique.
   Repeat without the English category. Respect source rate limits.
2. Challenge the leader. Search for the author's name, exact time or score,
   frame count, mechanic, “improvement” and “WIP” in relevant languages.
3. Open the source before excluding it. Check the reason for a rejection.
   A video of stage 11 alone cannot settle a category that ends at stage 31.
   Adding the lengths of separate videos cannot establish the finish time.

## Keep a dated receipt

Record the question, game, aliases, revision, rules, date, exact queries
and any gaps. For each contender give the author, a direct link, outcome,
clock, status and reason for matching or excluding it. Trace a mirror to
the original. Leave inaccessible evidence or incompatible clocks unresolved.

List the recognized record, best comparable evidence and reproducible
starting input separately. Mark unknowns and give the next test that could
change the answer. A failed search cannot rule out a stronger run.

Keep a faster but inaccessible source visible. Before comparing times,
confirm the clocks and rules match. Reaching the same goal reliably with
the published input establishes reproduction. Verify official rank with the
governing leaderboard.
Keep game images and private inputs out of the report.


## Select the starting input

For every category, put the strongest result from **each** source in a
table. Record the URL, search date, category, author, original input,
measurement, status and next check. Give a reason when a source has no
match. Keep better private or disputed results visible. Treat mirrors of
the same input as one run. Two links to that run do not prove two replays.

1. Check each source leader against the exact rules. If it fails, check
   the next candidate on that source. Compare counts only within a shared
   clock. Preserve original times alongside any independently timed result.
2. Run each distinct eligible input twice from power-on or its legal
   starting state. Record input and game SHA-256, emulator version, setup,
   route and first qualifying event. Check the previous frame, a near miss
   and an independent implementation or physical replay. Retain the reason
   for any mismatch. Never silently edit a movie to make it synchronize.
3. Pick the strongest reproduced input across sources by the declared
   objective and tie rule. Store its ID and evidence with the game.
   If a faster report lacks inputs, use the strongest reproducible seed
   and report the gap. With no verified input, keep the category unseeded.
4. Have another reviewer search for a stronger run before promotion.
   Repeat on a rules change, new lead, record claim or publication.
   Run the local checks and replay the accepted input where CI has access.

### Super Mario Bros. on NTSC

An unrestricted Any% ending and a finish at the World 8-4 axe answer
different questions. Check both. Search public file lists, including Gists,
for a reported movie even when the source calls its own copy private.
[AIOvernight’s upload](https://gist.github.com/AIOvernight/65898d18d25662f37e641ae35c3b9e48/2cc76754920f180c24ee0b3cf2400add8a3910db)
matches the SHA-256 that [RatNES](https://github.com/mikolalysenko/ratnes/blob/255b4129f56b58e6c44c18bc94bae727d0bb9dbf/docs/optimality.md#the-3389-frame-replay)
credits to Elián. Replaying it improved the starting input from 3,416 to
3,389 frames. Credit the uploader and the runner separately.

Check the goal even when the movie clock ranks the entire file. The
[shorter N1 recording](../../../Lemurs/NES/Games/SMB1/Baseline.md#short-recordings-and-ties)
ends 22 frames before victory and reaches it 1 frame later than HappyLee.
HappyLee’s 4:57.310 movie and 4:54.032 on the real-time clock describe
one performance. Preserve both labels. Never subtract a fixed offset from
other movies to infer their finish times.
