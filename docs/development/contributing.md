# Contributing

Contribution process: issues, branches, commits, pull requests, labels.

## Workflow

1. Open an issue from a template (`.github/ISSUE_TEMPLATE/`), with its labels and milestone.
2. Create a branch from `main`: `<type>/<issue number>-<topic>`, e.g. `feat/16-readonly-etc`.
3. Commit with [Conventional Commits](https://www.conventionalcommits.org/) messages.
4. Open a pull request from the template, with `Closes #<n>`.
5. Review fixes go into `fixup!` commits (`git commit --fixup=<sha>`).

## Issues

Title: `[TYPE] <title>`, written in French.

| TYPE | Use |
|---|---|
| `FEAT` | new behaviour of the image |
| `FIX` | something broken |
| `DOC` | documentation only |
| `REFACTOR` | same behaviour, new structure |
| `CHORE` | tooling, `Justfile`, build environment |
| `TEST` | writing or running tests |
| `CI` | GitHub Actions |

The body states the current situation, the planned changes and acceptance criteria that someone
else can check. Write `Depends on #<n>` when the issue needs another one merged first.

## Commits

`type(scope): summary` in English, imperative, lowercase, no final period:

```text
feat: signed dm-verity root
chore(justfile): add srv variants for clean and shell, document commands
```

## Pull requests

Same title as the issue. The body lists the changes file by file, the tests run with their command
and observed result, and the known limits. It ends with `Closes #<n>`.

## Labels

Reference: `.github/labels.yml`. Every issue has one `prio:` label, at least one `type:` label and a
milestone.

| Group | Labels | Rule |
|---|---|---|
| `prio:` | `P1-must`, `P2-should`, `P3-could`, `P4-last` | exactly one |
| `type:` | `feature`, `bug`, `config`, `docs`, `test`, `research`, `adr`, `security-design` | at least one |
| `ws:` | `A-onboarding`, `B-installer`, `C-partitioning`, `D-encryption-keys`, `E-homed`, `I-docs` | workstream, when relevant |
| `result:` | `works`, `partial`, `fails` | `type:research` only, once the outcome is known |

`type:config` covers mkosi, repart and image configuration. `type:security-design` marks a change to
the [security design](../security/security-design.md); `type:adr` an issue that needs an
[ADR](../adr/index.md).

## Milestones

| Milestone | Due | Goal |
|---|---|---|
| `J1-kickoff` | 2026-11-19 | workstream A done, site online, workstreams assigned |
| `J2-first-versions` | 2026-12-03 | P1 requirements implemented and tested |
| `J3-p1-complete` | 2026-12-17 | P1 requirements implemented and tested |
| `J4-final-demo` | 2027-01-11 | complete documentation, demonstration, R&D review |

## Syncing labels

GitHub holds the labels in use. After a change on GitHub, update `.github/labels.yml` in the same
PR as the change that needed it. To recreate a label from the file:

```sh
gh label create "<name>" --color "<color>" --description "<description>" --force
```

## AI assistants

`CLAUDE.md` and `.claude/skills/` hold the conventions above for Claude Code: workflow, languages,
writing style, and skills to draft issues, pull requests and documentation pages. The assistant may
write the text (commit messages, issues, pull requests) and the commands to run. The developer runs
builds and tests, commits, pushes and posts on GitHub.
