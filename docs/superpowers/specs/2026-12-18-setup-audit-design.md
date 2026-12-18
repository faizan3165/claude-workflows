# Setup audit: guided review and fix of an existing Claude Code setup

Date: 2026-12-18. Status: draft for approval (builder check done; open questions answered).

## Intent

People install `claude-workflows` on machines that already have years of Claude Code (and often Cursor) setup: global and repo rules, CLAUDE.md files with imports, hand-installed skills, plugins, hooks, MCP servers, sometimes several config profiles (`CLAUDE_CONFIG_DIR`). Stacking the workflows on top of that produces conflicts nobody sees: two rules that disagree, the same skill installed twice, imports that point nowhere, profiles that drifted apart, secrets sitting in config, and routing that never fires.

Faizan had to audit this by hand, with Claude, on both his personal and work laptops. This feature makes that audit part of setup and repeatable afterwards: a script finds the facts the same way every time, and Claude walks the user through fixing each finding, one at a time, with a backup before every change. Along the way the user can fold their own rules and skills into the workflows, so the router and the pre-PR gate use them.

## Goals

1. A read-only scan script that inventories the user's Claude Code setup and reports facts and mechanical problems, identically on every run.
2. A skill, `workflows:audit-setup`, that reads the scan, adds the judgement calls only Claude can make (conflicting or redundant rules, overlap with the workflows), and walks the user through fixes one finding at a time.
3. Every change is approved by the user first and backed up first, with a one-command restore for the whole run.
4. The user can fold their own rules and skills into the workflows through a local file that survives plugin updates.
5. Three ways to start it: a step in `SETUP.md`, `setup/install.sh --audit`, and `/workflows:audit-setup` any time later.

## Non-goals

- Users adding their own checks to the scan (decided: no; folding in covers rules and skills only).
- Windows. macOS and Linux shells only.
- Editing files inside an installed plugin's cache folder (updates overwrite them).
- Auditing repos other than the one Claude was started in.

## Anti-goals (a failure even if it technically works)

- A secret's value appears in the transcript, the scan output or a backup listing. The scan reports file, line and kind only.
- Any change without an explicit yes for that specific finding.
- Any change without a backup taken first.
- A long wall of findings the user has to read before anything happens. The walkthrough is one finding at a time.
- Two runs on an unchanged machine reporting different mechanical findings.

## Constraints

- Runs on the user's laptop with their own files; nothing is sent anywhere.
- Must work before the plugin is installed (the SETUP.md step runs before the installer), so the skill and script must be usable straight from the clone.
- Repo rules still win over everything (existing precedence in the router).
- The plugin ships no settings edits; local additions live in user-owned files.

## Approaches considered

- **A. Skill only.** Claude explores the machine each run. Simple, adaptive, but what gets found depends on how thorough the run is; findings differ between runs.
- **B. Scan script + skill (chosen).** A deterministic script produces the facts; the skill adds judgement and runs the fix loop. Same findings every run, fewer tokens; costs a shell script to maintain.
- **C. Interactive installer only.** The shell script asks yes/no itself. Rejected: it can't judge conflicts between rules, which is the part that needed Claude.

Faizan picked B on 2026-12-18.

## Design

### Parts and where they live

```
plugins/workflows/skills/audit-setup/
  SKILL.md        the walkthrough instructions
  scan.sh         the read-only scan (lives with the skill so it ships with the plugin
                  and is reachable from the clone before install)
```

Plus edits to `SETUP.md`, `setup/install.sh`, `README.md`, `setup/claude-md-block.md` (imports `workflows.local.md`), and a router row for "audit my setup".

### The scan (`scan.sh`)

Read-only. Never writes, never prints secret values. Safe to re-run. Output is plain text in fixed sections with one finding or fact per line, prefixed by a stable code, so Claude and tests can read it:

```
== PROFILES
PROFILE ~/.claude active
PROFILE ~/.claude-il alias=claude-il
== CLAUDE_MD
IMPORT ~/.claude-il/CLAUDE.md -> ~/.claude/CLAUDE.md ok
BROKEN_IMPORT ~/.claude/CLAUDE.md:12 -> ~/.claude/old.md
...
```

What it checks:

1. **Profiles.** Every `~/.claude*` folder that has a `settings.json` or `CLAUDE.md`, plus `$CLAUDE_CONFIG_DIR`. Which is active. Shell aliases or exports that set `CLAUDE_CONFIG_DIR` (zsh/bash rc files).
2. **CLAUDE.md chains.** Each CLAUDE.md in every profile and in the current repo; `@` imports resolved; broken imports; files over a size threshold.
3. **Rules.** `rules/` in each profile, the repo's `.claude/rules/`, `.cursor/rules/` (`.mdc`), `AGENTS.md`, `CONTRIBUTING.md`. The same rule file name in more than one place is flagged.
4. **Skills.** Each profile's `skills/` entries: broken symlinks, a name that also exists as a plugin skill or in another profile with different content.
5. **Plugins and marketplaces** per profile, from `enabledPlugins` / marketplace settings; the same plugin enabled from two marketplaces.
6. **Hooks** per profile and in the repo's `.claude/settings*.json`: event and command; a command whose script file doesn't exist.
7. **MCP servers.** Names from `~/.claude.json` and the repo's `.mcp.json`; their `env` blocks are included in the secrets check.
8. **Secrets.** Common key and password patterns in config files (CLAUDE.md, rules, settings incl. `env` blocks, MCP `env` blocks, HANDOFF-style notes in the repo root). Reports file, line, pattern kind and whether the file is tracked by git; never the value.
9. **Profile drift.** Rules, skills or hooks present in some profiles but not others.
10. **Routing health.** The router skill is reachable in each profile; the workflows prompt hook is present and not disabled (`disableAllHooks`); the managed CLAUDE.md block appears exactly once; `workflows.local.md` is imported by it.

**Redacted reads.** `scan.sh show <file>` prints a file with every secret value replaced by `[REDACTED:<kind>]`. The skill reads config files only through this (including the no-`jq` fallback), so judgement reading never puts a secret in the transcript. Proposed diffs for secret lines are shown redacted too.

**Before install.** The script finds the clone it lives in (its own path) and compares against the clone's `plugins/workflows/skills/` and the installer's skill list; managed-block and hook checks report `NOT_INSTALLED_YET` instead of a problem.

Settings files are JSON. The script uses `jq` when present; without it, the JSON-based sections print `NEEDS_JQ <section>` and the skill reads those files itself.

### The walkthrough (`SKILL.md`)

1. Ask scope once: user-level config only, or also the repo Claude was started in.
2. Run `scan.sh`. Read its output.
3. Add judgement findings the script can't make: rules that contradict each other, rules that duplicate each other, user rules or skills that overlap a workflows skill (candidates to fold in), stale instructions (e.g. rules referring to tools no longer installed).
4. Show a one-screen summary: counts per kind, most serious first.
5. Walk findings one at a time, in this order: secrets, broken things, conflicts, duplicates, fold-ins, tidy-ups. For each:
   - what it is and why it matters, in two or three plain lines;
   - the exact proposed change (diff or command);
   - the choice: **yes / skip / on purpose / change it / stop**. "On purpose" records the finding as intentional (see Profiles and remembered decisions) so later runs don't raise it again.
6. On yes: back up, apply, verify (re-read the file or re-run that scan section), say it's done.
7. End: what was changed, what was skipped, where the backup is, the one restore command.

Secrets come first and are never fixed by moving values around in the transcript. The fix offered is guidance (move it to an env var, keychain or secrets manager; rotate it). For settings and MCP `env` blocks the fix is to replace the literal with a reference (e.g. `${VAR}`) the user sets in their shell, not to delete it, so the tool keeps working. For other files, the line is removed after the user confirms they've saved the value elsewhere. If the file is tracked by git, the guidance says removal doesn't clear history, so the key must be rotated.

**Repo files** (tracked, team-shared) can be changed only with a yes that names them as shared with the team; conflicts between a user rule and a repo rule default to changing the user side.

### Profiles and remembered decisions

- A run started in any profile can fix findings in **any** profile it scanned, with a yes per finding and a backup per file (decided by Faizan). Fold-ins go to the `workflows.local.md` of the profile the finding is in; the walkthrough names the profile in every proposal.
- Drift findings offer: copy the item across, link it (shared file), or mark it on purpose.
- Intentional differences are remembered per profile in `<profile>/workflows.audit-decisions`, one line each: `<CODE> <subject>  # reason, YYYY-MM-DD`. The scan reads it and prints `MUTED <CODE> <subject>` instead of the finding, plus a muted count in the summary, so muted output is still deterministic. The file is user-editable; deleting a line brings the finding back.
- Writing to it is a change like any other: backed up and listed in `restore.sh`.

### Backups

- One folder per run: `~/.claude-workflows-backups/<YYYYMMDD-HHMMSS>/`.
- Before changing a file, copy it there under its full original path. Deleting a symlink records the link and its target in `manifest.txt`.
- The skill writes `restore.sh` in that folder as it goes; running it puts every changed file and link back.
- Nothing in the backup folder is ever shown in the transcript. Backups of files containing secrets keep the secret (they're the user's own files, on their own disk, mode 600), so restore is exact.

### Folding in the user's own rules and skills

- Local file per profile: `$CLAUDE_CONFIG_DIR/workflows.local.md` (default `~/.claude/workflows.local.md`). User-owned; plugin updates never touch it.
- Sections, each optional:

```
# Local workflow additions
## Routing        e.g. "deploy / release" -> my-deploy skill
## Pre-PR gate    e.g. also run `make lint-strict`; also run my-review agent
## Design         e.g. lead with my-design-system skill for product UI
## Conventions    rules that should apply everywhere the workflows run
```

- It's loaded every session by an `@workflows.local.md` import inside the managed CLAUDE.md block, so "Conventions" really apply everywhere, not only when a workflows skill runs. The router and the other skills treat its entries as extending their defaults and winning over them; the repo's own rules still win over both. (Changed from "one line in each skill": that only loaded the file when a skill fired, which would quietly weaken a rule moved into it.)
- The walkthrough proposes a fold-in when it finds a user rule or skill that overlaps a workflow. On yes, it adds an entry to the file (backup first). Moving a whole rule's text into the file is offered only when the original is a global rule that would otherwise be duplicated; the original is then removed with its own yes.

### Entry points

- **SETUP.md**: a new step before "Run the installer": offer the audit. If accepted, Claude follows `plugins/workflows/skills/audit-setup/SKILL.md` from the clone and runs `scan.sh` from there.
- **`setup/install.sh --audit`**: runs the normal install, then starts `claude "/workflows:audit-setup"`.
- **Any time**: `/workflows:audit-setup` or a plain request ("audit my Claude setup"); the router gets a row for it.

### Testing

- A fixture home folder under `tests/fixtures/` with a deliberately messy setup (broken import, duplicate skill, dead hook, fake secret, two drifting profiles, one finding muted by a decisions file). `tests/scan-test.sh` runs `scan.sh` with `HOME` pointed at it and compares output to an expected file.
- Run it twice and check the output is identical (determinism).
- Grep the output for the fake secret's value: must not appear.

## Left to the builder

- Exact secret patterns and the CLAUDE.md size threshold.
- Exact line codes in the scan output, as long as they're stable and documented at the top of `scan.sh`.
- Wording of the walkthrough prompts, within the order and choices above.
