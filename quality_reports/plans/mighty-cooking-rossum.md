# Plan: Install + adapt the academic workflow config for import_cnefe

**Status:** COMPLETED
**Date:** 2026-11-04

## Context

The user asked to read and adapt the forked workflow config (`.agents/`, `AGENTS.md`, `templates/`, `scripts`). None of it exists in `import_cnefe`. The repo holds only a small `targets` pipeline: `_targets.R` plus `R/{list_files_in_url,download_and_save_cnefe,utils}.R`. It downloads CNEFE 2010/2022 from the IBGE FTP and writes `data/{csv,parquet}`.

The sibling repo `aoplanduse` holds the same workflow, already pruned and adapted on 2026-08-24 to an R/`targets` pipeline. User decision (AskUserQuestion, this session): **do a full copy from aoplanduse and re-adapt it to CNEFE.** Pipeline bugs found in review are **flagged only, not fixed**.

## Steps

### 1. Copy from `../aoplanduse` (verbatim)
- `.agents/` → whole tree: 15 skills, 3 agents, 11 rules, 5 references, hooks, `scripts/statusline.sh`, `settings.json`, `WORKFLOW_QUICK_REF.md`.
- `templates/`: all 8 files.
- `quality_reports/`: the empty skeleton only (subdirectories + `.gitkeep`). No aoplanduse plans or logs.

The copy also brings `hooks/` (7 files) and `output-styles/` (2 files). Leave out `quality_reports/did_validation.md`. Add a `.gitkeep` to `specs/` and `preregistrations/`.

### 2. Re-adapt the 13 files that mention aoplanduse
The general rules (plan-first, session-logging, prompt-shaping, model-routing, exploration-*) stay as copied. Edit only the domain lines.

**Skills:**
- `commit:16`: drop the `figures/` mention.
- `deep-audit:10,34,40,59`: author line and `figures/**` paths.
- `promote-memory:20`: replace "aoplanduse".
- `capture-environment:130`, `replication-package:81`: inputs are public IBGE CNEFE, not restricted microdata.
- `review-r:17`: point at `R/*.R` and `_targets.R`.
- Leave the generic `scripts/R/_outputs/` paths in `audit-reproducibility`/`capture-environment` as they are.

**Rules, agents and references:**
- **`rules/r-code-conventions.md`**:
  - Set `paths:` to `R/**/*.R`, `_targets.R`.
  - Drop §4 (maps/figures; this repo has none) and the RAIS/H3/geocoding domain bullets.
  - Replace those with CNEFE pitfalls:
    - fixed-width 2010 layout;
    - 2022 column renames done by position, not by name;
    - lat/lon parsing;
    - `ssl_verifypeer = FALSE`;
    - `system("unzip")` depending on the system binary;
    - `tempdir()` reuse across UFs;
    - preserving IBGE code types.
- **`rules/quality-gates.md`**:
  - Set `paths:`.
  - Remove the figures section and `crew` items.
  - Keep the gates advisory.
- **`rules/orchestrator-research.md`, `rules/replication-protocol.md`**:
  - Set `paths:`.
  - Swap the RAIS examples for CNEFE ones. The verification checklist becomes:
    - `tar_make()` completes;
    - one output per UF × year × file type;
    - row counts are non-zero;
    - lat/lon are within Brazil's bounding box.
- **`agents/verifier.md`**: rewrite the pipeline-specific checks:
  - `download_and_save` branches;
  - `data/parquet/{year}/{arquivos,coordenadas}/` contains 27 UFs;
  - no `crew` (this repo doesn't use it).
- **`references/agent-fleet.md`, `WORKFLOW_QUICK_REF.md`, `rules/orchestrator-protocol.md:89`**: replace `figures/`/`crew`/maps mentions.
- **Sweep**: `grep -rniE 'aoplanduse|\bRAIS\b|\bh3\b|crew|figures/|geocodebr|school'` on the copied tree; fix the stragglers.
- `paths:` frontmatter edits are low priority. `.agents/rules` is not auto-loaded (Claude Code reads only `.claude/rules`), so `paths:` matters only for deep-audit's check. Edit them anyway, for consistency.
- **Missing scripts:** `references/model-versions.md` and `scheduled-routines.md` cite `.agents/scripts/{check-model-versions,nightly-repro-check}.sh`. Neither exists, in aoplanduse or here. Accept as-is and note it in MEMORY.md.

### 3. Write the root files
- **`AGENTS.md`**: same structure as aoplanduse's: What it does · Core Principles · Folder Structure · Commands · Quality (advisory) · Skills · **Pipeline main steps**, at function-level depth per `[LEARN:workflow]`. Content comes from the code read this session:
  - `year` → `get_files_links` (`list_zipfiles_in_url`, `map(year)`) → `download_and_save` (`download_and_save_cnefe`, `cross(year, get_files_links)`);
  - 2010 = fixed-width `.txt` read with `readr::read_fwf` + `parzer`;
  - 2022 = two FTP folders (`Arquivos_CNEFE`, `Coordenadas_enderecos`) read with `fread`;
  - outputs go to `data_raw/{year}/{file}/{uf}/` and `data/{csv,parquet}/{year}/{file}/`.

  ⚠️ flags, documented and not fixed:
  1. **Every link set is processed twice.** `cross(year, get_files_links)` builds 4 branches. `year` is unused in the command, so it is left out of the depend hash, and each year's link set runs twice. `_targets/meta` confirms this: the 4 branches pair up by `depend` hash.
  2. The 2022 link list is the union of both FTP folders, pasted onto both prefixes. It assumes identical file names in the two folders, which is unverified.
  3. The 2022 TO link error noted in the code comments.
  4. `R/script_coordenada_enderecos.R` is a legacy standalone script. It is not sourced and writes to `./coordenadas_enderecos/`.
  5. The R version is unclear. `renv.lock` says R 4.3.1, the `renv/library` has R-4.1/4.2, and R-4.3.2 is installed.
  6. `download_and_save` returns a `lapply` of `gc()` output. The outputs are not tracked as `format = "file"`, so `targets` can't detect deleted or stale data files.
- **`CLAUDE.md`** = `@AGENTS.md`. Claude Code reads `CLAUDE.md`, not `AGENTS.md`; this is the same pattern as `ipeadatalake`.
- **`MEMORY.md`**: an empty `[LEARN]` scaffold, plus entries for the ⚠️ items above and two environment facts:
  - git needs `-c safe.directory=*` on this UNC share;
  - the R version (item 5).
- **`.gitignore`**: no change. `/data/*` and `/data_raw/*` are already ignored, and the hooks write only to `~/.claude/sessions/` and `quality_reports/session_logs/`.

### 4. Flag, don't change
`.agents/settings.json` is **inert**: Claude Code loads only `.claude/settings.json`. The same hooks already run from global `~/.claude/settings.json`, so activating the local copy would make every hook fire twice. It is kept as a portable reference, and AGENTS.md says so.

## Proposed customizations (for later; not in this plan)
- A `validate_cnefe` target: per UF × year, check the row count against IBGE's published totals, the share of NA lat/lon, and the bounding box. It turns the verifier checklist into a real gate.
- Track outputs with `format = "file"`, so `targets` sees deleted or stale data (⚠️6).

## Not doing
- No pipeline code changes. No global `~/.claude` edits. No `git config --global safe.directory` change. No commit.

## Verification
- `ls` the copied tree. File counts should match aoplanduse: 15 skills, 3 agents, 11 rules, 8 templates.
- Run the sweep grep for aoplanduse terms. It should return nothing outside legitimate generic prose.
- Every path cited in AGENTS.md (`R/*.R`, targets names, `data/...`) should exist. Check by grep against `_targets.R` and `ls`.
- Read AGENTS.md back for references to deleted skills or scripts.
- Pipeline not run (config-only change); reported as skipped.
- Write a session log to `quality_reports/session_logs/2026-11-04_adapt-workflow-config.md`.
