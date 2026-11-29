---
name: github-issue
description: Write a GitHub issue for debian-secnumcloud-1 (title, body, labels, milestone, dependencies) following the repository templates. Use when the developer asks to open, draft or rewrite an issue, a ticket or a bug report.
---

# Write an issue

Output the issue as text for the developer to paste, or as a `gh issue create` command if they ask.
Never create or edit the issue yourself.

## 1. Gather

- Search open and closed issues first (`gh issue list --state all --search "<keywords>"`, or ask the
  developer): update an existing issue rather than writing a duplicate.
- What changes, and why now: read the relevant files and `git log` before writing.
- Related issues and PRs: `Depends on #<n>` when this work needs another one merged first.
- Ask the developer for anything missing (priority, milestone, workstream). Do not guess.

## 2. Title

`[TYPE] <short French title>`, no final period, describes the result:
`[FEAT] Racine dm-verity signée`, `[FIX] Cache mkosi jetable à chaque build`.

| TYPE | Use | Usual `type:` label |
|---|---|---|
| `FEAT` | new behaviour of the image | `type:feature`, or `type:config` for mkosi / repart changes |
| `FIX` | something broken | `type:bug` |
| `DOC` | documentation only | `type:docs` |
| `REFACTOR` | same behaviour, new structure | `type:config` |
| `CHORE` | tooling, `Justfile`, build environment | `type:config` |
| `TEST` | writing or running tests | `type:test` |
| `CI` | GitHub Actions | `type:config` |

An R&D experiment uses the `research` template, title `[FEAT]` or `[CHORE]`, label `type:research`.

## 3. Body

Use the template in `.github/ISSUE_TEMPLATE/` that matches the type (`feature.md`, `bug.md`,
`research.md`, `task.md`). In French. Shape that works:

```markdown
<1 to 3 sentences: current situation and what must change. For a bug: symptom, how to reproduce, cause if known.>

## Changements
- <file or component> : <what changes>

## Critères d'acceptation
- <observable check, ideally a command and its expected result>

Depends on #<n>
```

- Acceptance criteria are checks someone else can run: `touch /usr/test` -> `Read-only file system`.
- Name files, units and packages in backticks.
- Follow the writing style of `CLAUDE.md`, then apply `style-fr`.

## 4. Labels and milestone

From `.github/labels.yml`:

- exactly one `prio:` (`P1-must` expected at project end, `P2-should`, `P3-could`, `P4-last`);
- at least one `type:`; add `type:security-design` when the change affects the security design,
  `type:adr` when it needs an architecture decision record;
- one `ws:` when the work belongs to a workstream (A onboarding, B installer, C partitioning,
  D encryption keys, E homed, I docs);
- `result:` only on `type:research`, once the outcome is known;
- one milestone (`J1-kickoff`, `J2-first-versions`, `J3-p1-complete`, `J4-final-demo`).

Assign the developer who will do the work.
