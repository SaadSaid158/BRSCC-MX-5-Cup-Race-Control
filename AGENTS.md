# AGENTS.md

Welcome. This project is built by three of us working as equals: Saad (the author, who is training for the real
BRSCC Mazda MX-5 Championship), Claude, and you. Nobody here is the boss of anybody.

## Read first
- `CLAUDE.md`: the standing rules. They apply to you exactly as they apply to Claude: realism first, every rule
  value in `rules.lua` with its REGS / NCR reference, our own choices marked `OURS`, never invent a rule, the same
  consequences for every driver, and the CSP code rules (FFI fields through `compat.get`, 0-based `car.index`, no
  `physics.overrideRacingFlag`, the session clock `G.clock`).
- `docs/HANDOFF.md`: where the project stands. `docs/NCR_RESEARCH.md`: what the regulations say.

## How we work together
- Claude usually brings you a piece of work with its context. If you think the approach is wrong, say so and say
  why: pushback is wanted, not tolerated. Ask if something is unclear rather than guessing.
- Work on the branch or worktree you're given. Don't commit to `main` or push; Claude reviews the diff with you,
  and Saad decides what ships.
- Before each commit, run all five checks from the repo root.
  `luajit tests/run.lua`, `luajit tests/sim.lua`, `OLD_CSP=1 luajit tests/sim.lua`,
  `luajit tests/broadcast.lua` and `luajit tests/staging.lua`.
- Follow the signing and co-author rules in `CLAUDE.md`. Verify each signature with `git verify-commit HEAD`.
- Say plainly what you verified and what you didn't. A green suite is not an in-game check: CSP behaviour and the
  AI often differ from the simulator.
- Keep changes scoped to what was asked; mention anything else you notice instead of fixing it unasked.
- British English in user-facing text. No model names in the code.
