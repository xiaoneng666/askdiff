---
name: askdiff-cc
description: Launch askdiff UI scoped to one Claude Code session's edits, across all subrepos under its cwd. Use when `/askdiff` doesn't fit — i.e. cwd is a multi-repo parent or you want to filter to one specific CC session out of several running in parallel.
user-invocable: true
allowed-tools: Bash, AskUserQuestion
---

Thin wrapper around `~/.claude/bin/askdiff-cc.sh`. The script does
everything (session resolution, jsonl scan, multi-repo diff with path
rewrite, askdiff CLI launch) in a single shell process.

## Step 1 — run the script

Pass whatever comes after `/askdiff-cc` as the single arg (may be empty).
Read `<command-args>` strictly from the message that invoked this skill —
do not infer from prior turns, `SessionStart` hook context, or memory.

```bash
ASKDIFF_CC_PPID=$PPID ~/.claude/bin/askdiff-cc.sh "<command-args>"
```

Selector semantics (script handles all of these):

| `<command-args>` | meaning |
|---|---|
| (empty) | invoking session — current CC process |
| 8+ hex chars | UUID prefix — live OR closed session |
| anything else | name substring against `~/.claude/sessions/*.json` (live only) |

Show the script's stdout to the user verbatim. Exit 0 = launched (or
refreshed). Exit 1 = error; surface the stderr line.

## Step 2 — only if exit code is 2 (ambiguous selector)

stderr will contain exactly:

```
AMBIGUOUS:UUID:<selector>          (or NAME:<selector>)
CANDIDATE:<uuid>|<name>|<cwd>
CANDIDATE:<uuid>|<name>|<cwd>
...
```

Parse the CANDIDATE lines and call AskUserQuestion with one option per
candidate (label: `<name> · <short-uuid>`, description: `<cwd>`), plus a
"Cancel" option. Re-invoke the script with the chosen full UUID:

```bash
ASKDIFF_CC_PPID=$PPID ~/.claude/bin/askdiff-cc.sh "<chosen-uuid>"
```
