# Neural Harmonics UI

Begin owner-facing explanations with a brief summary and an ASCII diagram. Include a visual mockup for interface work.

## Package boundaries

Keep SwiftUI and AppKit components reusable across Caronte and Virgy. Use the [product map](README.md) to choose the owning module. Keep `../terminal-kit` and its dependency `../agent-providers` as sibling checkouts. Preserve third-party pins unless an upgrade is requested.

Hosts supply storage, permissions, session identity and provider execution. Preserve host-specific capabilities such as Caronte's direct SSH and Virgy's remote folder browser. Keep drawer state scoped to each library. Reconcile against the complete catalog and preserve drafts on persistence errors.

## Verification

Run `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test` here. For shared API or interaction changes, check both apps with `./nh test caronte` and `./nh test virgy` from `../nh-deployment`. Verify affected window, keyboard and focus behavior on an active desktop. Report any skipped checks.

## Commits and pushes

Check Git status before and after work. Preserve the current branch and unrelated edits. Use Conventional Commits and keep commits local unless a push is explicitly authorized. Read each affected sibling's `AGENTS.md` before editing it. For coordinated commits and pushes, read `../nh-deployment/AGENTS.md` and `../nh-deployment/.agents/skills/nh-project-git/SKILL.md`. Verify required Terminal Kit changes remotely first. Push NH-UI and verify its full remote SHA before advancing either app.
