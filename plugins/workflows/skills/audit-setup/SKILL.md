---
name: audit-setup
description: Guided audit of a person's own Claude Code setup - profiles, CLAUDE.md files and imports, rules (Claude and Cursor), skills, plugins, hooks, MCP servers, secrets in config, drift between profiles, and whether workflow routing works - then walks them through fixing each finding one at a time, with their yes and a backup before every change, and folds their own rules and skills into the workflows. Use for "audit my Claude setup", "check my rules / skills / hooks", "clean up my Claude config", during setup before installing the workflows, or via /workflows:audit-setup.
---

# Audit my setup

A script finds the facts the same way every time; you add judgement and walk the person through the fixes. Their files, their machine: nothing changes without a yes for that exact finding, and nothing changes before it is backed up.

## Hard rules

- **Never put a secret value in the conversation.** Read config files only with `bash "<scan>" show <file>`, which masks secrets. Never `cat`, `Read`, `grep` or `jq` a config file directly. Proposed changes to a line that held a secret are shown masked too.
- **One finding at a time.** Never dump the full list and ask what to do.
- **A yes covers one finding.** "Yes to all" is fine only when the person says it, and only for the group you are in.
- **Back up first, every time** (see Backups). No backup, no change.
- **Never edit inside a plugin cache folder** (`*/plugins/cache/*`): updates overwrite it. Change the person's own files instead.
- **Team-shared repo files** (tracked in git) change only after a yes that names them as shared with the team. When a personal rule conflicts with a repo rule, propose changing the personal side.
- The repo's own rules still win over everything this audit adds.

## 1. Scope

Ask once: "Check just your own Claude setup, or also this repo (`<repo name>`)?" Recommend including the repo when Claude was started inside one.

## 2. Scan

`<scan>` is `scan.sh` in this skill's folder. Run:

```bash
bash "<scan>" [--repo "<repo root>"] [--clone "<claude-workflows clone>"] > "<tmp>/scan.txt"
```

Pass `--clone` only when running from SETUP.md before install. Read the output; the line codes are documented at the top of `scan.sh`. `NEEDS_JQ <SECTION>` means read those settings files yourself, through `show`. `MUTED` lines are differences the person already marked on purpose: leave them alone unless asked.

## 3. Judgement

Read the CLAUDE.md files, rules and skills the scan listed (through `show`) and add what a script can't see:

- **Conflicts:** two rules that tell Claude opposite things (push policy, commit style, comments, which tool to use).
- **Duplicates:** the same rule in several places (global and repo, Claude and Cursor), or a personal skill doing a workflows skill's job (`SAME_AS_WORKFLOWS_SKILL`).
- **Fold-ins:** a personal rule or skill that belongs inside a workflow: a deploy skill the router should send "ship" to, an extra check the pre-PR gate should run, a design system the design workflow should lead with.
- **Stale instructions:** rules naming tools, paths, plugins or MCP servers that the scan shows are gone.

## 4. Summary

One screen: counts per kind from `== SUMMARY` plus your judgement findings, most serious first, then "Start with the first one?"

## 5. Walk through, one finding at a time

Order: secrets → broken (imports, skill links, dead hooks, bad JSON, routing) → conflicts → duplicates and drift → fold-ins → tidy-ups.

For each finding, show:

1. **What it is**, in plain words, with the file and the profile it lives in.
2. **Why it matters**, in one or two lines.
3. **The exact change**: a diff, or the commands you'd run, naming every file it touches.
4. The choice: **yes / skip / on purpose / change it / stop**.

- **yes:** back up, apply, verify (re-run the scan or `show` the file and check the finding is gone), say it's done in one line.
- **skip:** move on; it comes back next run.
- **on purpose:** add `<CODE> <subject>  # <their reason>, <YYYY-MM-DD>` to `workflows.audit-decisions` in the profile the finding belongs to (back it up first). `<CODE> <subject>` is the finding line up to, not including, its status or `present=`/path details, so the scan prints it as `MUTED` next time. Deleting the line brings it back.
- **change it:** take their version, show the new change, ask again.
- **stop:** go to the wrap-up.

### Fixes by kind

- **Secrets:** say which file and line, never the value. In a settings or MCP `env` block, replace the literal with a reference (`"${OPENAI_API_KEY}"`) and tell them to export the variable in their shell profile or keychain; don't delete it, or the tool stops working. In other files, remove the line after they confirm the value is saved somewhere else. If the scan says `tracked`, removing it does not remove it from git history: the key must be rotated.
- **Broken import / dead hook / broken skill link:** offer to point it at the right file if you can find it, or remove it.
- **Drift between profiles:** copy the item across, link one shared file into both, or mark it on purpose. Differences between work and personal profiles are often deliberate; ask before assuming.
- **Duplicate skill:** keep one (ask which), remove or link the other.
- **Routing:** missing router or hook → install or enable the workflows plugin; managed block missing or duplicated → re-run `setup/install.sh`; `ROUTE_HOOK disabled` → `disableAllHooks` is on in that profile, which turns off every hook; only change it if they want hooks back.

### Fold-ins

Their additions live in `workflows.local.md` in the profile's config folder (default `~/.claude/workflows.local.md`). The managed CLAUDE.md block imports it, so it applies every session; plugin updates never touch it. Sections, each optional:

```markdown
# Local workflow additions
## Routing
## Pre-PR gate
## Design
## Conventions
```

Add one line per fold-in under the right section, e.g. `- "deploy", "release" → my-deploy skill` or `- the gate also runs \`make lint-strict\``. Moving a whole global rule's text into `## Conventions` is offered only when the same rule exists in several places; the old copies are removed one yes at a time.

## Backups

- One folder per run: `~/.claude-workflows-backups/<YYYYMMDD-HHMMSS>/`, created with `mkdir -p` and `chmod 700`.
- Before changing a file, copy it to `<backup>/<its full path>` with `cp -p`, then `chmod 600` the copy.
- Append a line per change to `<backup>/manifest.txt`: `<time> <changed|created|removed-link> <path> [-> <link target>]`.
- Keep `<backup>/restore.sh` up to date as you go: one `cp -p "<backup>/<path>" "<path>"` per changed file, `rm -f "<path>"` per created file, `ln -sfn "<target>" "<path>"` per removed link.
- Never show a backup's contents in the conversation.

## 6. Wrap up

- What changed (one line each) and what was skipped.
- Muted findings added this run.
- The backup folder and the undo command: `bash <backup>/restore.sh`.
- Restart Claude Code if settings, hooks, plugins or CLAUDE.md changed.
