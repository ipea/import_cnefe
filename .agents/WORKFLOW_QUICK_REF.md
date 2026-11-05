# Workflow Quick Reference

**Model:** Contractor (you direct, Claude orchestrates)

---

## The Loop

```
Your instruction
    ↓
[PLAN] (if multi-file or unclear) → Show plan → Your approval
    ↓
[EXECUTE] Implement, verify, done
    ↓
[REPORT] Summary + what's ready
    ↓
Repeat
```

---

## I Ask You When

- **Design forks:** "Option A (fast) vs. Option B (robust). Which?"
- **Code ambiguity:** "Spec unclear on X. Assume Y?"
- **Replication edge case:** "Just missed tolerance. Investigate?"
- **Scope question:** "Also refactor Y while here, or focus on X?"

---

## I Just Execute When

- Code fix is obvious (bug, pattern application)
- Verification (tolerance checks, tests, compilation)
- Documentation (logs, commits)
- Plotting (per established standards)
- Deployment (after you approve, I ship automatically)

---

## Quality Gates (No Exceptions)

| Score | Action |
|-------|--------|
| >= 80 | Ready to commit |
| < 80  | Fix blocking issues |

---

## Non-Negotiables

- **Paths:** all relative to the repo root (`./data_raw/`, `./data/`).
- **Figures:** none in this repo; if added, load `/dataviz` first (publication-ready).
- **IBGE codes / CEP:** keep as character; rename columns by name, not position.
- **Tolerance thresholds:** row counts per UF exact unless the change is intended; schema exact; see `replication-protocol.md`.

---

## Preferences

**Visual:** Publication-ready maps — see the palette/theme conventions above, no placeholder styling.
**Reporting:** Concise; state assumptions and tradeoffs, don't narrate every step.
**Session logs:** Always (post-plan, incremental, end-of-session).
**Replication:** Report before/after numbers on any change to a join, filter, or aggregation — don't change silently. See `replication-protocol.md`.

---

## Exploration Mode

For experimental work, use the **Fast-Track** workflow:
- Work in `explorations/` folder
- 60/100 quality threshold (vs. 80/100 for production)
- No plan needed — just a research value check (2 min)
- See `.agents/rules/exploration-fast-track.md`

---

## Next Step

You provide task → I plan (if needed) → Your approval → Execute → Done.
