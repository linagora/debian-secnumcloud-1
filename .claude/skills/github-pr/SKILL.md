---
name: github-pr
description: Write a pull request for debian-secnumcloud-1 from the current branch (title, body with changes, tests and known limits, labels, Closes). Use when the developer asks to open, draft or describe a PR, or to summarise a branch for review.
---

# Write a pull request

Output the PR as text for the developer to paste, or as a `gh pr create` command if they ask.
Never push or open the PR yourself.

## 1. Gather

```sh
git log --oneline origin/main..HEAD
git diff --stat origin/main...HEAD
git diff origin/main...HEAD
```

- Read the linked issue (number from the branch name `<type>/<n>-<topic>`): its acceptance criteria
  are what the Tests section must answer.
- Ask the developer for the test results. Never write a test as passed without their output.

## 2. Title and labels

- Title: the issue title, `[TYPE] <French title>`.
- Labels and milestone: copy them from the issue, add any the diff justifies (`type:docs` if docs
  changed, `type:security-design` if the security design changed).

## 3. Body

Template: `.github/pull_request_template.md`. In French. Shape that works:

```markdown
<1 to 3 sentences: what the image does now that it did not before.>

## Changements
- `<file>` : <what it does, and why when it is not obvious>
- Divergence avec le prototype : <only if the change differs from roddhjav/server>

## Tests (<commands used, e.g. just build cloudimg,dev ; just vm-create no-firstboot>)
- <check> : <observed result> : OK

## Limites connues
- <what does not work yet, and why if known>

## ADR à valider
- [ADR-NNNN](docs/adr/NNNN-short-title.md) : <decision in one line>. À valider par la relecture ;
  statut `Proposed` -> `Accepted` avant la fusion.

Closes #<n>
```

- One bullet per file or group of files, in the order a reviewer reads them.
- Tests report what was observed, with the command. A check not run is not listed, or is listed under
  Limites connues.
- Limites connues: real limits with their cause (`localectl set-locale` -> `Access denied`, policy
  shipped by the Debian `systemd` package). Remove the section if there are none.
- ADR à valider: list every ADR the PR adds or changes with status `Proposed`, so reviewers know they
  must validate the decision, not only the code. Remove the section if the PR has no ADR.
- Follow the writing style of `CLAUDE.md`, then apply `style-fr`.

## 4. Before review

- Commits follow Conventional Commits; review fixes are `fixup!` commits, squashed by the developer
  before merge if the reviewer asks.
- Docs changed: `zensical build --clean --strict` passes (give the command, the developer runs it).
- ADR in the PR: once reviewers approve the decision, the developer sets its status to `Accepted`, in the
  ADR and in the table of `docs/adr/index.md`, in a last commit before merge.

## 5. After merge

Remind the developer of what the merge calls for, and draft the text:

- A choice between several options was made: write the ADR (`docs/adr/`, skill `docs-page`).
- It was an experiment (`type:research`): write the R&D journal entry and set the `result:` label.
- Behaviour visible to an administrator changed: update the docs page.
- Known limits: open an issue only for a limit someone will fix before the last milestone. Group
  related limits in one issue. The others stay documented in the PR, and in the docs if users meet them.
