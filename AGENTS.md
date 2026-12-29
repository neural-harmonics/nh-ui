# Neural Harmonics UI

Begin owner-facing explanations with a brief summary and an ASCII diagram. Include a visual mockup for interface work.

## Package boundaries

Keep SwiftUI and AppKit components reusable across Caronte and Virgy. Use the [product map](README.md) to choose the owning module. Keep `../terminal-kit` and its dependency `../agent-providers` as sibling checkouts. Preserve third-party pins unless an upgrade is requested.

Hosts supply storage, permissions, session identity and provider execution. Preserve host-specific capabilities such as Caronte's direct SSH and Virgy's remote folder browser. Keep drawer state scoped to each library. Reconcile against the complete catalog and preserve drafts on persistence errors.

## Verification

Run `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` here. For shared API or interaction changes, check both apps with `./nh test caronte` and `./nh test virgy` from `../nh-deployment`. Verify affected window, keyboard and focus behavior on an active desktop. Report any skipped checks.

## Commits and pushes

Read `../nh-deployment/AGENTS.md` and `../nh-deployment/.agents/skills/nh-project-git/SKILL.md` for coordinated development. Check Git status before and after work.

## Required development workflow

1. Check status, branch, remotes and open PRs first. For every new task automatically create a short-lived branch from current `origin/main` before editing. Use `feature/`, `fix/`, `release/`, `refactor/`, `docs/`, `chore/` or `hotfix/` followed by a lowercase slug. Continue an existing branch only for the same task. Preserve unrelated changes and use a separate worktree when needed.
2. Never work, commit or push directly on `main`, including emergency fixes. Never bypass hooks, disable protection or force-push. Keep changes focused and use Conventional Commits. Run the repository checks and review changes for sensitive or unintended content.
3. Keep commits local until the owner requests a push. That request includes publishing the topic branch and opening or updating its PR into `main`. Describe the change, affected repositories, verification evidence, dependency changes and deployment impact. Watch the GitHub Actions checks and report failures or skipped tests.
4. Require the current PR build and tests to pass against up-to-date main, resolve conversations and clear conflicts. Missing, skipped, cancelled, stale or unavailable checks block merging. A push never approves a merge, deployment or release. Only squash merge through GitHub after the owner explicitly approves that PR and revision. Recheck after every change. Preserve branches with outstanding work.
5. Merge dependency PRs first, then update consumers with the actual merged commit IDs. Never pin an unmerged topic in an application PR. Use the hub's `./nh console` Development view or `./nh pr` commands when available. Read affected repositories' instructions before cross-repository work.

Required GitHub check: `NH nh-ui build and test`. Run Swift package tests and build public Caronte with this candidate. Verify private Virgy separately in its dependency-update PR.
