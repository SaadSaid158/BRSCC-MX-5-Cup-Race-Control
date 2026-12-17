# AGENTS.md

This project is built by Saad (the author, training for the real BRSCC Mazda MX-5 Championship), Claude and you.
**Saad decides what the project is. Claude is project lead (Saad's decision, 17 December 2026): Claude sets the
work, reviews every change and owns the conventions. You work to Claude's briefs.** Your view is still wanted:
if you think an approach is wrong, say so and say why. But you suggest; you don't decide.

## Read first
- `CLAUDE.md`: the standing rules. They apply to you exactly as they apply to Claude: realism first, every rule
  value in `rules.lua` with its REGS / NCR reference, our own choices marked `OURS`, never invent a rule, the same
  consequences for every driver, and the CSP code rules (FFI fields through `compat.get`, 0-based `car.index`, no
  `physics.overrideRacingFlag`, the session clock `G.clock`).
- `docs/HANDOFF.md`: where the project stands. `docs/NCR_RESEARCH.md`: what the regulations say.

## Don't introduce things
Do the brief, and only the brief. **Don't add new conventions, schemes or process**, even ones that seem better.
Propose them to Claude instead, and they only happen if Claude and Saad agree. This means, for example:
- **Versions:** plain `X.Y.Z` only, set by Claude. Every shipped change bumps the patch number (0.6.7, 0.6.8 ...).
  No `-rc`, `-beta`, `-dev` or any other suffix. (The `0.6.6-rc1` labels you introduced became the project's
  versioning by accident and had to be undone.)
- **Design:** Broadcast A2 is frozen until community feedback. No new visual styles, themes or variants.
- **Structure:** no new folders, file layouts, test frameworks, build steps, branches naming schemes or document
  formats beyond what the brief asks for.
- **Scope:** if you notice something else that needs doing, write it in your report. Don't fix it unasked.

## How we work together
- Work on the branch, worktree or folder you're given. Don't commit to `main` and don't push. Claude reviews your
  diff, and Saad decides what ships.
- Before each commit, run all five checks from the repo root:
  `luajit tests/run.lua`, `luajit tests/sim.lua`, `OLD_CSP=1 luajit tests/sim.lua`,
  `luajit tests/broadcast.lua` and `luajit tests/staging.lua`.
- Follow the signing and co-author rules in `CLAUDE.md`. Verify each signature with `git verify-commit HEAD`.
- Say plainly what you verified and what you didn't. A green suite is not an in-game check: CSP behaviour and the
  AI often differ from the simulator.
- British English in user-facing text. No model names in the code.
