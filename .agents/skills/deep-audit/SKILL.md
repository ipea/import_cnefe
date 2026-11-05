---
name: deep-audit
description: |
  Deep consistency audit of the repository's Claude Code configuration
  (AGENTS.md, .agents/, templates/) and executable code. Launches 4 parallel
  specialist agents to find factual errors, code bugs, and cross-document
  inconsistencies. Then fixes all issues and loops until clean.
  Use when: after making broad changes to .agents/ or AGENTS.md, before
  releases, or when user says "audit", "find inconsistencies", "check everything".
author: Claude Code Academic Workflow (adapted for import_cnefe)
version: 1.0.0
allowed-tools: ["Read", "Write", "Edit", "Bash", "Glob", "Grep", "Task"]
disable-model-invocation: true
---

# /deep-audit — Repository Infrastructure Audit

Run a comprehensive consistency audit across `AGENTS.md`, `.agents/`, `templates/`, and executable code, fix all issues found, and loop until clean.

## When to Use

- After broad changes to `.agents/` (new skills, rules, hooks) or `AGENTS.md`
- Before releases or major commits
- When the user asks to "find inconsistencies", "audit", or "check everything"

## Workflow

### PHASE 1: Launch 4 Parallel Audit Agents

Launch these 4 agents simultaneously using `Task` with `subagent_type=general-purpose`.

#### Agent 1: AGENTS.md Content Accuracy
Focus: `AGENTS.md`
- All file/folder paths mentioned actually exist on disk (`R/`, `data/`, `data_raw/`, `_targets.R`, etc.)
- All skill/agent/rule names mentioned match actual directories under `.agents/`
- Commands listed (e.g. `targets::tar_make()`, `renv::restore()`) are real, runnable commands — not references to nonexistent scripts
- No stale counts (skill/agent/rule counts) from a prior state

#### Agent 2: Executable Code Quality
Focus: **all** executable code in the repo — `.agents/hooks/*.py`, `.agents/hooks/*.sh`, `.agents/scripts/*.sh`, and `R/*.R`/`_targets.R` (apply `r-code-conventions.md`, not the hook checks below, to the latter).

Hook-specific checks (Stop/PreToolUse/SessionStart protocols, `CLAUDE_PROJECT_DIR` usage, hash-length consistency) apply only to `.agents/hooks/`:

- No remaining `/tmp/` usage in anything that manages state (should use `~/.claude/sessions/`)
- Hash length consistency (`[:8]` across all hooks)
- Proper error handling — **fail-open pattern** where the docstring promises it (top-level `try/except` with `sys.exit(0)`). Python `read_text()` must catch `UnicodeError` (not just `OSError`) if the script is promised fail-open for corrupt files. Bash `set -u` without `set -e` or explicit post-command checks does NOT catch command failures — verify.
- **Docstring-claim ↔ implementation parity.** If a function's docstring describes "bidirectional parity" / "fail-open" / "exits 1 on X", the implementation must match.
- **Config-map entries point at live targets.** Keyword dicts, path maps, and rule registries should not contain dead entries (e.g. rule files that don't exist — check every `.agents/settings.json` hook `command` path resolves).
- JSON input/output correctness (stdin for input, stdout/stderr for output)
- Exit code correctness: (a) exit 2 + reason on stderr (legacy), or (b) exit 0 + JSON `{"decision": "block", "reason": "..."}` on stdout (modern — `log-reminder.py` uses this)
- `from __future__ import annotations` for Python 3.8+ compatibility
- Correct field names from hook input schema (`source` not `type` for SessionStart)
- PreCompact hooks print to stderr (stdout is discarded by the harness)

#### Agent 3: Skills and Rules Consistency
Focus: `.agents/skills/*/SKILL.md`, `.agents/agents/*.md`, `.agents/rules/*.md`
- Valid YAML frontmatter in all files
- `allowed-tools` actually covers every tool the skill body invokes (e.g. body spawns `Task` but `Task` absent from `allowed-tools` → runtime permission error or silent bypass)
- Rule `paths:` frontmatter references directories that actually exist in this repo (`R/**`, `_targets.R`, not stale `Slides/**`/`Quarto/**`/`scripts/**`)
- No cross-references to deleted skills/agents/rules/references (grep for `.agents/skills/<deleted-name>`, `.agents/agents/<deleted-name>.md`, `.agents/rules/<deleted-name>.md` against what's actually on disk)
- No contradictions between rules
- `AGENTS.md`'s "Skills Quick Reference" matches actual skill directories

#### Agent 4: Cross-Document Consistency
Focus: `AGENTS.md`, `README.md`, `MEMORY.md`, `CHANGELOG.md`
- Any counts or file/skill/rule names mentioned agree with what's on disk
- No stale references to files this project doesn't have (e.g. a `guide/` or `docs/index.html` this repo never had)
- Directory-tree descriptions match actual structure

### PHASE 2: Triage Findings

Categorize each finding:
- **Genuine bug**: Fix immediately
- **False alarm**: Discard (document WHY it's false for future rounds)

Common false alarms to watch for:
- `allowed-tools` linter warning — known linter bug (Claude Code issue #25380), field IS valid
- Counts in old session logs — historical records, not user-facing docs
- Counts in `CHANGELOG.md` under past version headings — snapshots; do NOT update
- `log-reminder.py` outputting `{"decision": "block"}` with `sys.exit(0)` — this IS the modern Claude Code Stop-hook block protocol, NOT a bug

### PHASE 3: Fix All Issues

Apply fixes in parallel where possible. For each fix:
1. Read the file first (required by Edit tool)
2. Apply the fix
3. Verify the fix (grep for stale values, check syntax)

### PHASE 4: Loop-until-dry or Declare Clean

After fixing, launch a fresh set of 4 agents to verify. This is the **loop-until-dry** primitive ([`orchestrator-protocol.md`](../../rules/orchestrator-protocol.md)):
- **Converge** when a round surfaces **0 new genuine issues** (deduped on file+issue) — declare clean and report summary.
- If new issues found → fix and loop again.
- **Fallback cap: 5 loops** bounds a non-converging audit; a finding that survives rounds N and N+2 is escalated to the user rather than re-patched.

## Key Lessons (hook-specific bug classes to check for)

| Bug Pattern | Where to Check | What Went Wrong |
|-------------|---------------|-----------------|
| Hook exit codes | All Python hooks | Exit 2 in PreCompact silently discards stdout |
| Hook field names | post-compact-restore.py | SessionStart uses `source`, not `type` |
| State in /tmp/ | All Python hooks | Should use `~/.claude/sessions/<hash>/` |
| Hash length mismatch | All Python hooks | Some used `[:12]`, others `[:8]` |
| Missing fail-open | Python hooks `__main__` | Unhandled exception → exit 1 → confusing behavior |
| Python 3.10+ syntax | Type hints like `dict \| None` | Need `from __future__ import annotations` |
| Missing directories | Referenced in rules but never created | e.g. `quality_reports/<subfolder>/` |
| Stale hook/settings.json path references | `.agents/settings.json`, rules, `AGENTS.md` | Removed or renamed hooks still mentioned somewhere |

## Output Format

After each round, report:

```
## Round N Audit Results

### Issues Found: X genuine, Y false alarms

| # | Severity | File | Issue | Status |
|---|----------|------|-------|--------|
| 1 | Critical | file.py:42 | Description | Fixed |

### Verification
- [ ] No stale counts (grep confirms)
- [ ] All hooks have fail-open + future annotations
- [ ] No dangling cross-references to deleted skills/agents/rules

### Result: [CLEAN | N issues remaining]
```
