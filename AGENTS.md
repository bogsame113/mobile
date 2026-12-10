# AGENTS.md — veryfyd_mobile

See **[CLAUDE.md](./CLAUDE.md)** for this repo's agent instructions. It is the single
source of truth — tech stack, local setup, key modules, API surface, the mandatory
adversarial test loop, and the non-negotiables. This file exists only so tools that look
for `AGENTS.md` find their way there. Nothing here overrides it.

Read `CLAUDE.md` before changing code in this repo. The rules below are restated so that
no agent can reach a merge without having seen them, but every repo-specific detail —
the verification command, the PR target branch, what counts as a schema change — lives in
`CLAUDE.md`'s **Adversarial test loop** section, not here.

## Before you open a PR

- **Every code change** — implementation, fix, or refactor — goes through the adversarial
  loop. Small diffs do not get a shorter version of it.
- Spawn an **adversarial agent** in its own context, briefed to assume the change is
  wrong: edge cases, business logic contradicting this repo's documented rules,
  regressions across every surface the diff touches. It runs the suite rather than
  reasoning about whether it would pass.
- Fix every finding, then repeat with a **new** agent — never the one that raised them.
- The loop clears only on **zero findings** against code you have not touched since.
  Open the PR then, and not before.

## After you open it

- Read the review comments. A requested change means: resolve it, run the loop again from
  the top until it clears, then push.
- Once the PR is clear — loop clean, reviewers satisfied — merge it without asking. This
  is the one carve-out from the "never merge without approval" non-negotiable, and it
  covers that merge and nothing else.
- **Exception — schema and migration changes do not auto-merge.** Hold the ready-to-merge
  PR and get explicit approval from the user for the merge itself. `CLAUDE.md` names what
  counts as a schema change in this repo.

If the `adversarial-reviewer` skill is available in your setup, it is the brief to use for
the adversarial pass.
