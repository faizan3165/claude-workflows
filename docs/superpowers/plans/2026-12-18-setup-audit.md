# Setup Audit Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship `workflows:audit-setup`: a deterministic read-only scan of a user's Claude Code setup plus a guided walkthrough that fixes each finding with the user's yes and a backup first, and lets them fold their own rules and skills into the workflows.

**Architecture:** `scan.sh` (bash, `jq` optional) prints stable, sorted, coded lines per section and has a `show <file>` mode that prints a file with secrets masked. `SKILL.md` drives the conversation from that output. A user-owned `workflows.local.md` per profile is imported by the managed CLAUDE.md block; `workflows.audit-decisions` per profile mutes findings marked "on purpose".

**Tech Stack:** bash (macOS + Linux), POSIX tools, `jq` when present, git; Claude Code plugin skills.

**Spec:** `docs/superpowers/specs/2026-12-18-setup-audit-design.md`

## Global Constraints

- The scan never writes anything and never prints a secret value; secrets appear only as `file:line kind`.
- Every change in the walkthrough needs a yes for that finding and a backup taken first.
- Same machine state → byte-identical scan output (lines sorted within a section, `$HOME` printed as `~`).
- macOS and Linux only; no Windows paths.
- Never edit files inside a plugin cache folder.
- Repo rules win over `workflows.local.md`, which wins over skill defaults.
- Backups: `~/.claude-workflows-backups/<YYYYMMDD-HHMMSS>/`, original full paths kept, `manifest.txt`, generated `restore.sh`, files mode 600.

## Review Focus

1. A profile folder path containing spaces (e.g. `~/Library/Application Support/...` or a quoted alias) must be scanned, not split. → Task 2 fixture includes a profile skill path with a space.
2. A secret on the same line as harmless text (`token: abc123... # main`) must be fully masked by `show`, and a line with two secrets must mask both. → Task 4 test.
3. `jq` missing must not crash the scan or drop non-JSON sections. → Task 3 test runs with `PATH` stripped of `jq`.
4. A decisions line whose finding no longer exists must not error or print a stale `MUTED` line. → Task 4 test.
5. Running from a clone before install (no plugin installed) must report `NOT_INSTALLED_YET`, not `missing`. → Task 3 test with `--clone` fixture.

---

### Task 0: Commit the routing hook already in the working tree

**Files:** `plugins/workflows/hooks/hooks.json`, `plugins/workflows/hooks/route-prompt.sh`, `plugins/workflows/.claude-plugin/plugin.json`, `README.md` (already edited, uncommitted)

- [ ] **Step 0:** `git switch -c setup-audit` (the repo is on `main`; all tasks commit to this branch).
- [ ] **Step 1:** Run `claude plugin validate plugins/workflows`. Expected: `✔ Validation passed`.
- [ ] **Step 2:** Commit those four paths: `git commit -m "Ship a prompt hook that reminds Claude to route every prompt"`.

### Task 1: Fixture home and test harness

**Files:**
- Create: `tests/fixtures/home/` (a fake `$HOME`), `tests/expected/scan.txt`, `tests/scan-test.sh`
- Create (stub): `plugins/workflows/skills/audit-setup/scan.sh` (prints only `== PROFILES` header; exit 0)

**Interfaces:**
- Produces: `tests/scan-test.sh` runs `HOME=tests/fixtures/home CLAUDE_CONFIG_DIR=tests/fixtures/home/.claude bash plugins/workflows/skills/audit-setup/scan.sh --repo tests/fixtures/repo --clone .` and diffs against `tests/expected/scan.txt`; runs it twice and diffs the two runs; greps both outputs for `FAKE-SECRET-VALUE-123` and `sk-FAKEFAKEFAKEFAKEFAKEFAKE` and fails if either is found. Exit 0 only if all three pass.

Fixture contents (all fake):
- `.claude/` (active): `settings.json` with one `UserPromptSubmit` hook to `~/.claude/hooks/missing.sh` (dead) and `env: {"API_TOKEN": "FAKE-SECRET-VALUE-123"}`; `CLAUDE.md` with `@~/.claude/gone.md` (broken) and `@rules.md` (ok); `skills/dup-skill/SKILL.md`; `skills/broken -> /nonexistent`.
- `.claude-work/`: `settings.json`, `CLAUDE.md`, `skills/dup-skill/SKILL.md` with different content, `rules/commits.md`; `workflows.audit-decisions` muting one drift finding.
- `.zshrc` with `alias claude-work='CLAUDE_CONFIG_DIR=~/.claude-work claude'`.
- `.claude.json` with one MCP server whose `env` holds `sk-FAKEFAKEFAKEFAKEFAKEFAKE`.
- `../repo/` (`tests/fixtures/repo`): `.cursor/rules/commits.mdc`, `CLAUDE.md`, `.mcp.json`.

- [ ] **Step 1:** Create the fixture and write `tests/expected/scan.txt` by hand from the code tables in Tasks 2–4 (the full expected output for this fixture).
- [ ] **Step 2:** Run `bash tests/scan-test.sh`. Expected: FAIL (diff shows everything missing).
- [ ] **Step 3:** Commit: `git commit -m "Add a messy fixture setup and the scan test harness"`.

### Task 2: Profiles, CLAUDE.md chains, rules, skills, drift

**Files:** Modify `plugins/workflows/skills/audit-setup/scan.sh`

**Interfaces:**
- Produces: `scan.sh [--repo <dir>] [--clone <dir>]` and `scan.sh show <file>`; sections in this order, each starting `== NAME`, lines sorted with `LC_ALL=C sort`:

| Section | Lines |
|---|---|
| PROFILES | `PROFILE <dir> active\|inactive`, `ALIAS <rcfile>:<line> <alias> -> <dir>` |
| CLAUDE_MD | `CLAUDE_MD <file> <lines>`, `IMPORT <file>:<line> -> <target> ok`, `BROKEN_IMPORT <file>:<line> -> <target>`, `LARGE_CLAUDE_MD <file> <lines>` (over 400 lines) |
| RULES | `RULE <claude\|cursor\|agents\|contributing> <file>`, `SAME_RULE_NAME <basename-without-ext> <file1> <file2>` |
| SKILLS | `SKILL <profile> <name> link\|dir`, `BROKEN_SKILL_LINK <path> -> <target>`, `DUPLICATE_SKILL <name> <path1> <path2>` (only when `SKILL.md` content differs) |
| DRIFT | `DRIFT <rule\|skill\|hook> <name> present=<p1,p2> missing=<p3>` |

Profiles = `$CLAUDE_CONFIG_DIR` plus every `$HOME/.claude*` dir containing `settings.json` or `CLAUDE.md`. Paths print with `$HOME` → `~`. Rc files read: `~/.zshrc ~/.bashrc ~/.bash_profile ~/.zprofile ~/.profile`.

- [ ] **Step 1:** Run `bash tests/scan-test.sh`; note the failing sections are PROFILES–DRIFT.
- [ ] **Step 2:** Implement those five sections; handle paths with spaces (Review Focus 1: add `skills/my skill/SKILL.md` to `.claude-work` in the fixture and its `SKILL` line to expected).
- [ ] **Step 3:** Run `bash tests/scan-test.sh`. Expected: those sections match; later sections still differ.
- [ ] **Step 4:** Commit: `git commit -m "Scan profiles, CLAUDE.md imports, rules, skills and drift"`.

### Task 3: Plugins, hooks, MCP, routing health

**Files:** Modify `scan.sh`

**Interfaces:**

| Section | Lines |
|---|---|
| PLUGINS | `PLUGIN <profile> <id> enabled\|disabled`, `DUPLICATE_PLUGIN <profile> <name> <id1>,<id2>` |
| HOOKS | `HOOK <settings-file> <event> <command>`, `DEAD_HOOK <settings-file> <event> <missing-path>` (first path-like token under `~`, `$HOME` or `/` that doesn't exist; `${CLAUDE_PLUGIN_ROOT}` commands are skipped) |
| MCP | `MCP <file> <server-name>` |
| ROUTING | `ROUTER <profile> ok\|missing\|NOT_INSTALLED_YET`, `ROUTE_HOOK <profile> ok\|missing\|disabled\|NOT_INSTALLED_YET`, `MANAGED_BLOCK <profile> count=<n>`, `LOCAL_IMPORT <profile> ok\|missing` |

JSON is read with `jq`; if `jq` isn't on `PATH`, each JSON section prints only `NEEDS_JQ <SECTION>`. `NOT_INSTALLED_YET` when `workflows@claude-workflows` isn't in the profile's `enabledPlugins` and `--clone` points at a dir containing `plugins/workflows/skills/router/SKILL.md`. `disabled` when the profile sets `disableAllHooks: true`.

- [ ] **Step 1:** Add to `tests/scan-test.sh` a second run with `PATH` lacking `jq` (build a temp bin dir with symlinks to the tools the script uses, minus `jq`); assert it exits 0, prints `NEEDS_JQ PLUGINS`, `NEEDS_JQ HOOKS`, `NEEDS_JQ MCP`, and still prints the CLAUDE_MD section. Run it. Expected: FAIL.
- [ ] **Step 2:** Implement the four sections and the `NEEDS_JQ` fallback.
- [ ] **Step 3:** Run `bash tests/scan-test.sh`. Expected: PLUGINS–ROUTING match expected (fixture has no workflows plugin enabled + `--clone .` → `NOT_INSTALLED_YET`, Review Focus 5); the no-`jq` run passes.
- [ ] **Step 4:** Commit: `git commit -m "Scan plugins, hooks, MCP servers and routing health"`.

### Task 4: Secrets, masked show, muted decisions, summary

**Files:** Modify `scan.sh`

**Interfaces:**
- SECRETS: `SECRET <file>:<line> <kind> tracked|untracked`. Kinds and patterns: `anthropic_or_openai` `sk-[A-Za-z0-9_-]{20,}`; `github` `gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}`; `aws` `AKIA[0-9A-Z]{16}`; `slack` `xox[abpr]-[A-Za-z0-9-]{10,}`; `assignment` `(password|passwd|secret|token|api[_-]?key)["']?[[:space:]]*[:=][[:space:]]*["']?[^[:space:]"',]{6,}` (case-insensitive). Files scanned: every CLAUDE.md, rules file, settings*.json, `~/.claude.json`, repo `.mcp.json`, repo root `*.md`. `tracked` = `git -C <dir> ls-files --error-unmatch` succeeds.
- `scan.sh show <file>`: prints the file with each match's value replaced by `[REDACTED:<kind>]` (for `assignment`, only the value part after `:`/`=`). Exit 2 if the file doesn't exist.
- Muting: lines in `<profile>/workflows.audit-decisions` of the form `<CODE> <subject>  # ...` replace a matching finding with `MUTED <CODE> <subject>`; a decision with no matching finding prints nothing (Review Focus 4).
- SUMMARY (last section): `COUNT <CODE> <n>` for every finding code with n > 0, plus `COUNT MUTED <n>`.

- [ ] **Step 1:** Add to `tests/scan-test.sh`: `scan.sh show tests/fixtures/home/.claude/settings.json` must not contain `FAKE-SECRET-VALUE-123` and must contain `[REDACTED:`; a fixture line `token: FAKE-SECRET-VALUE-123 # main sk-FAKEFAKEFAKEFAKEFAKEFAKE` in `.claude-work/rules/commits.md` must show both values masked (Review Focus 2); a stale decision line in `.claude/workflows.audit-decisions` must produce no output. Run. Expected: FAIL.
- [ ] **Step 2:** Implement SECRETS, `show`, muting and SUMMARY.
- [ ] **Step 3:** Run `bash tests/scan-test.sh`. Expected: PASS end to end (expected diff, determinism, no secret value anywhere).
- [ ] **Step 4:** Document the line codes in a comment block at the top of `scan.sh` (the tables above, one line per code).
- [ ] **Step 5:** Commit: `git commit -m "Scan for secrets without printing them, add masked file reads and remembered decisions"`.

### Task 5: The walkthrough skill

**Files:** Create `plugins/workflows/skills/audit-setup/SKILL.md`

**Interfaces:**
- Consumes: `scan.sh` codes and `show` (Tasks 2–4).
- Produces: skill `workflows:audit-setup`; files it may write: `<profile>/workflows.local.md`, `<profile>/workflows.audit-decisions`, `~/.claude-workflows-backups/<ts>/{manifest.txt,restore.sh,<full paths>}`.

Frontmatter description must trigger on "audit my Claude setup", "check my rules/skills/hooks", "clean up my Claude config". Body, in the spec's order: scope question → run `bash "<this skill's dir>/scan.sh" --repo <cwd> --clone <clone if known>` → read config files only via `scan.sh show` → judgement findings (contradicting rules, duplicate rules, overlap with workflows skills → fold-in candidates, stale instructions) → one-screen summary → findings one at a time in order secrets, broken, conflicts, duplicates, fold-ins, tidy-ups, each with what/why (2–3 lines), the exact change (masked for secret lines), the profile it touches, and **yes / skip / on purpose / change it / stop** → on yes: backup (copy to `<backup>/<full path>`, chmod 600, append to `manifest.txt` and to `restore.sh` a `cp`/`ln -sfn` line), apply, verify by re-running the relevant scan or `show` → end summary with changed/skipped, backup dir and `bash <backup>/restore.sh`. Spec rules to copy in verbatim: secret fixes (`${VAR}` for env blocks, rotate if tracked), team-shared repo files need a yes naming them as shared, user side changes by default, never edit plugin cache folders, `workflows.local.md` section names (`## Routing`, `## Pre-PR gate`, `## Design`, `## Conventions`), decisions line format `<CODE> <subject>  # reason, YYYY-MM-DD`.

- [ ] **Step 1:** Write `SKILL.md`.
- [ ] **Step 2:** Run `claude plugin validate plugins/workflows`. Expected: passes and lists `skills: workflows:audit-setup`.
- [ ] **Step 3:** Dry run against the fixture: `HOME=$PWD/tests/fixtures/home claude --plugin-dir plugins/workflows -p "/workflows:audit-setup — fixture run: list the findings in walkthrough order and the first proposed change; do not apply anything"`. Expected: output names the secret first, shows no `FAKE-SECRET-VALUE-123`, and proposes a `${VAR}` change for the `env` block.
- [ ] **Step 4:** Commit: `git commit -m "Add the guided setup audit walkthrough"`.

### Task 6: Entry points, local additions import, docs

**Files:**
- Modify: `setup/claude-md-block.md` (add a line `@workflows.local.md` inside the block, with one sentence: local additions extend the workflows; repo rules still win)
- Modify: `setup/install.sh` (flag `--audit`: after the install finishes, `exec claude "/workflows:audit-setup"`; listed in the usage line; `--dry-run --audit` prints the command instead)
- Modify: `SETUP.md` (new step before "Run the installer": offer the audit; if yes, follow `plugins/workflows/skills/audit-setup/SKILL.md` from the clone, passing `--clone <clone path>`)
- Modify: `plugins/workflows/skills/router/SKILL.md` (row: "audit / check / clean up my Claude setup" → `workflows:audit-setup`; precedence list gains `workflows.local.md` between repo rules and skill defaults)
- Modify: `README.md` (skill table row; "What the installer changes" gains `--audit` and the two local files)

- [ ] **Step 1:** Run `bash setup/install.sh --dry-run --audit 2>&1 | tail -2`. Expected before the change: `unknown option: --audit`.
- [ ] **Step 2:** Make the five edits.
- [ ] **Step 3:** Run it again. Expected: last line `+ claude /workflows:audit-setup`. Run `bash tests/scan-test.sh` (PASS) and `claude plugin validate plugins/workflows` (passes).
- [ ] **Step 4:** Commit: `git commit -m "Offer the setup audit from SETUP.md, the installer and the router"`.
