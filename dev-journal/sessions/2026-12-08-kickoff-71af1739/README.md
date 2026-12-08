# Session 2026-12-08 kickoff (transcript 71af1739)

One interactive Claude Code session (Claude Opus 5.5, effort medium), single agent, no swarm, no controller
scratch folder. These are the records that existed; the transcript itself is not copied (see Sources).

## Timeline (UTC; git times in the commit file are PST, UTC−8)

| Time (UTC) | Owner message / event | Result |
|---|---|---|
| 09:16:15 | "read the spec" | Summarised `docs/specs/initial-spec.md` (10 lines) and listed open questions |
| 09:16:31 | "go ahead and scaffold the module" | `5031b72` scaffold (committed 09:18:54); no remote existed yet |
| 09:23:42 | Owner commits the exe-inventory spec | `d28c90e` (515 lines) |
| 09:24:14 | "create a GitHub repo and push it - make repo public and then work on the spec that I just added - ask me if you have any questions" | Public repo created, `main` pushed; CI run 48029123770 passed on all three OSes |
| 09:26:27 | Owner answers 4 design questions (question form) | See "Owner decisions" below |
| 09:35:56 | | `d3c7175` Get-EzExecutableInventory pushed; CI run 48031068208 failed on Windows (2 tests) |
| 09:37:16 | | `eec86c6` fix; CI run 48031291653 passed on all three OSes |
| 09:39:11 | "bump the actions to v5" | `78ec350`; CI run 48031660259 passed; Node 20 warning remained for upload-artifact@v5 |
| 09:41:52 | "bump upload-artifact to v7" | `15ccbce`; CI run 48032084247 passed, no Node 20 warning |
| 09:47:55 | "delete the /tmp/ezprobe-585732 test folder" | Two probe files deleted by name and the folder removed (09:48:01 UTC); no recursive delete |
| 09:48:13 | "write a dev journal entry for this session" | This archive |

## Owner decisions (question form, 09:26:27 UTC)

| Question | Answer | Reason |
|---|---|---|
| Which exes appear and which get hashed | "All exes, hash every one (Recommended)" | Not recorded |
| How far "restartable" goes | "Resume + reuse cache (Recommended)" | Not recorded |
| Extra columns | "Size + LastWriteTime, Version info, Hard-link detection" (Signature status not picked) | Not recorded |
| C:\Windows by default | "Exclude by default" (the agent's question listed no recommended option) | Not recorded |

Other owner instructions, verbatim in the timeline: make the repo public; actions to v5; upload-artifact to v7;
delete the probe folder.

## Gates

- Local (Linux, PowerShell 7.6.9, Pester 6.3.0, PSScriptAnalyzer 1.25.0): `./build.ps1` — analyzer no findings;
  67 passed, 0 failed, 2 skipped; coverage 93.45%.
- CI run 48032084247 (final): ubuntu / macos / windows each 67 passed, 0 failed, 2 skipped; coverage 93.41% /
  93.18% / 91.82%.
- Performance check (`session-scripts/perf.ps1`, Linux, `/usr/lib` `*.so`): 1,449 files, 227 MB; cold 7.7 s,
  from cache 0.7 s.

## Incidents and surprises

1. PSScriptAnalyzer's first run on the scaffold reported 12 findings; fixed in code, plus one rule
   (PSUseDeclaredVarsMoreThanAssignments) excluded for tests only as a Pester false positive.
2. dcg blocked two commands: an inline `pwsh -c` with runtime expansion (moved to a script file) and, during this
   journal, a redirect to a computed path (rewritten to a literal path).
3. `UnixStat` is a note property added by the PowerShell FileSystem provider; a raw .NET `FileInfo` lacks it, so
   hard-link detection returned nothing on Linux until it used `Get-Item` (found by the smoke test).
4. A new test found duplicate sets tying on wasted bytes because a hard link was counted as a copy; ordering now
   counts physical files.
5. Second analyzer pass: 20 findings (a parameter named `$PSCmdlet`, list output, test helper verb, positional
   `Join-Path`); all fixed in code.
6. Windows CI failed 2 Windows-only tests: a mocked folder walker left the stats hashtable empty under strict
   mode; the caller now initialises it (`eec86c6`).
7. upload-artifact@v5 still targets Node 20 (checked in its action.yml); v6 and v7 run on Node 24.

## Files

- `commit-msgs/0dc5abc..15ccbce.txt` — every commit in the range, full message.
- `session-scripts/` — scratch scripts the agent ran: `lint-details.ps1` (analyzer findings with lines),
  `probe.ps1` / `probe2.ps1` (UnixStat and hard-link probes), `smoke.ps1` (end-to-end check), `perf.ps1`.

## Sources

- git: `0dc5abc..15ccbce` (6 commits, 0 merges, 28 files, +2,341 / −3, of which 515 lines are the owner's spec).
- GitHub Actions runs 48029123770, 48031068208, 48031291653, 48031660259, 48032084247 (`gh run view`).
- Transcript 71af1739-57e1-423e-9510-1b0657bc2431 (Claude Code, read, not copied).
- Beads: none existed in the project (`br list` returned 0 issues).
