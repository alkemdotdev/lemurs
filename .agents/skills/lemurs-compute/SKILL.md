---
name: lemurs-compute
description: Plan bounded compute for a Lemurs search or assess its measured cost and throughput.
---

# Plan a search budget

- Divide the search by mechanism or by disjoint intervals. Set a stopping
  condition, a resource limit and a test for accepting each result.
- Check active jobs, memory, disk and available processors. Keep the
  requested models and settings. Give each job its own scratch directory.
- Count actual workers, candidates and verified finishes. Report elapsed
  time, work per second and any cost assumptions. Measure the benefit of
  parallel work before expanding it.
- Share immutable inputs. Reuse a build only when the compiler, core, game
  revision, model and settings match. Start a fresh process for each cold replay.
