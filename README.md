# claude-workflows

A Claude Code setup you can hand to your own Claude. You talk in plain words ("fix this", "is this ready for a PR?", "polish this screen"), and it picks and chains the right skills:
- a full pre-PR gate that works for any language or stack
- design skills that cooperate instead of clashing
- graphify codebase maps
- Next.js App Router conventions

## Install

Paste this to Claude Code:

> Read https://raw.githubusercontent.com/faizan3165/claude-workflows/stable/SETUP.md and set me up.

Claude looks at what you already have, asks what you want (always-on modes, design, marketing, diagrams, security, codebase maps, a goodbye mode, terminal add-ons), shows you the plan, and installs only after your yes. Three house rules are on by default (no AI credit in commits, push back on ideas, short replies): Claude goes over them with you, and you can drop any or add your own. Cloning the repo and telling Claude "set this up" works too. To do it by hand:

```bash
git clone --depth 1 --branch stable https://github.com/faizan3165/claude-workflows ~/.cache/claude-workflows/repo
bash ~/.cache/claude-workflows/repo/setup/install.sh --help     # what you can pick
bash ~/.cache/claude-workflows/repo/setup/install.sh            # add --with <names> for extras, --without <names> to leave parts out
bash ~/.cache/claude-workflows/repo/setup/install.sh --remove <names>   # take any of it back out
```

Nothing is installed without you choosing it: `--help` lists every name, `--dry-run` prints every change and makes none of them, and the run ends with what it left out, what each of those does, and the commands to add or remove any part later.

Add `--audit` to open Claude Code on the setup audit straight after installing, or run `/workflows:audit-setup` any time.

Restart Claude Code afterwards. **Updates:** setup asks whether you want them automatically. With a yes, Claude Code checks this repo a few minutes into a session and loads new versions of the workflows and mods the next time you start it. Updates come from the `stable` branch, which only moves to a new version after its tests pass on GitHub. They still run on your computer without you reviewing them first. Switch it any time in `/plugin`, Marketplaces, `claude-workflows`, or by asking Claude.

The `CLAUDE.md` block, the linked skills and most other plugins only update when you ask Claude to "update claude-workflows". By hand, run `git -C ~/.cache/claude-workflows/repo pull` and then the installer with `--update`: it updates what you have and never brings back something you left out.

## Works on

| | macOS | Linux and WSL | Windows |
|---|---|---|---|
| Setup, workflows, audit | Yes | Yes | With [Git for Windows](https://git-scm.com/downloads/win) |
| `byebye` | Yes | Yes | Yes |
| `dev-servers` | Yes | Yes, with `lsof` | Not yet |
| `paste-preview` | In Rex, Ghostty, kitty and iTerm2 | In Ghostty and kitty (new) | Not yet |

It is used every day on macOS. On Linux and Windows the tests and a real install run on GitHub for every change, but nobody has used it there daily yet. If something breaks, [open an issue](https://github.com/faizan3165/claude-workflows/issues). Setup only offers what works on your system.

## What you get

**This repo's plugin, `workflows`:**

| Skill / agent | What it does |
|---|---|
| `workflows:router` | Maps plain requests (debug, build, review, ship, UI, explain, diagram, plan) to skill chains, so you never type skill names. A prompt hook shipped with the plugin reminds Claude to route every prompt and open its reply with `Workflow: <name>` |
| `workflows:pre-pr` | The full gate: scope → hygiene (secrets, debug leftovers, local files) → the repo's own format/lint/typecheck/test/build commands, discovered from its docs, CI, task runner and hooks, with failures checked against the base branch → test coverage → migrations → code review and parallel review agents → security, UI and rules passes → blast radius → live test → a ready/not-ready report |
| `workflows:blast-radius` | Answers "what could this break?" for a change you made or are planning: every caller and consumer by name, what could fail and how, and what it can't see. The pre-PR gate uses it too, with a short version in the quick check |
| `workflows:design-workflow` | One lead and one critic per design task. impeccable leads product UI, taste-skill leads landing pages, ui-ux-pro-max is the reference library, and the project's tokens and DESIGN.md win |
| `workflows:audit-setup` | A guided audit of your existing Claude Code setup: a read-only scan (profiles, CLAUDE.md imports, rules, skills, plugins, hooks, MCP servers, secrets, drift between profiles, routing), then one finding at a time with your yes and a backup before each change. Folds your own rules and skills into the workflows through `workflows.local.md` |
| `workflows:codebase-map` | How to use graphify on a project: build once, query instead of re-reading, keep it fresh, keep it out of git |
| `workflows:nextjs-stack` | Next.js App Router + React 19 + Tailwind v4 + shadcn/ui + React Hook Form + Zod conventions, with full form and error-handling examples |
| agents `structure-checker`, `code-reviewer`, `simplify-reviewer`, `quality-checker` | The review stage of the gate, for any language |

**Terminal add-ons, all opt-in (`--with <name>`):** an image preview for pasted screenshots, coloured pills for the servers Claude starts, a goodbye mode that wraps up and closes a session, and a status line that shows context used, your 5-hour limit with a bar and a reset countdown, your weekly limit as a percentage, and the folder, branch, model and profile. The status line fits itself to the window: one line when there is room, two when there isn't, and it never wraps. It needs `jq`, and `CLAUDE_WORKFLOWS_STATUSLINE_ICONS=0` swaps its icons for words in a terminal without a Nerd Font.

**Installed from their own repos (not copied here). Each one is optional (`--without <name>`); the workflows do that step themselves when a skill is missing:**

| | Source | License |
|---|---|---|
| superpowers (debugging, plans, TDD, verification) | [obra/superpowers](https://github.com/obra/superpowers), through [Anthropic's marketplace](https://github.com/anthropics/claude-plugins-official) | MIT |
| mattpocock-skills (code review, PR bodies, grilling) | [mattpocock/skills](https://github.com/mattpocock/skills) | MIT |
| taste-skill (landing pages) | [Leonxlnx/taste-skill](https://github.com/Leonxlnx/taste-skill) | MIT |
| diagram-design | [cathrynlavery/diagram-design](https://github.com/cathrynlavery/diagram-design) | MIT |
| impeccable (product UI design) | [pbakaus/impeccable](https://github.com/pbakaus/impeccable) | Apache-2.0 |
| ui-ux-pro-max (UX reference) | [nextlevelbuilder/ui-ux-pro-max-skill](https://github.com/nextlevelbuilder/ui-ux-pro-max-skill) | MIT |
| security-audit | [cloudflare/security-audit-skill](https://github.com/cloudflare/security-audit-skill) | MIT |
| graphify | [Graphify-Labs/graphify](https://github.com/Graphify-Labs/graphify) (PyPI `graphifyy`) | Apache-2.0 |

**Optional extras** (`--with`):

| | Source | License |
|---|---|---|
| `ponytail` | [DietrichGebert/ponytail](https://github.com/DietrichGebert/ponytail) | MIT |
| `adhd` | [ayghri/i-have-adhd](https://github.com/ayghri/i-have-adhd) | MIT |
| `hallmark` | [nutlope/hallmark](https://github.com/nutlope/hallmark) | MIT |
| `marketing` | [coreyhaines31/marketingskills](https://github.com/coreyhaines31/marketingskills) | MIT |
| `byebye` | This repo, [plugins/byebye](plugins/byebye) | MIT |
| `paste-preview` | This repo, [plugins/paste-preview](plugins/paste-preview) | MIT |
| `dev-servers` | This repo, [plugins/dev-servers](plugins/dev-servers) | MIT |

**`byebye` is the fun one.** Say "let's log off" or "byebyeeee" (any number of e's). Claude stops what it started, updates your notes, tells you about uncommitted work and says bye, then the session closes itself 5 seconds later. It stays open if Claude still needs an answer from you or you start typing, and `claude --resume` brings a closed session back. It needs Claude Code 2.1.353 or newer. To get only this, without the rest of the setup, type this in Claude Code:

```
/plugin install byebye --marketplace faizan3165/claude-workflows@stable
```

**`paste-preview` and `dev-servers` are for the terminal.** Both need Claude Code 2.1.353 or newer. `dev-servers` also installs on its own the same way as `byebye`, and so does `paste-preview`, except in Rex: use the setup there.

- **`paste-preview`**: paste a screenshot and a large preview fills the chat area while the prompt stays free. While it's open, new output from Claude waits behind it, and shows when you close it. Typing or Esc hides it; clicking `[Image #1]` in the prompt shows it again. It works in Ghostty and kitty on macOS and Linux, and in Rex and iTerm2 (3.5 or newer) on macOS. On Linux, images that aren't PNG need ImageMagick, and nobody has tried it on a Linux desktop yet. Over SSH it is meant to work from the same terminals, but that has only been simulated so far. Inside tmux (3.3 or newer) in Ghostty or kitty it needs `set -g allow-passthrough on` and `set -g focus-events on` in `~/.tmux.conf`; if they're missing, it says so. It stays off for tmux in iTerm2, which would ask permission for every picture. In Rex, Claude Code needs a setting before it starts: setup asks which terminal you use and adds it for you.
- **`dev-servers`**: every server Claude starts in the background gets a coloured pill above the prompt. Click one for a live, scrollable log, or use the keys below. It needs `lsof` and works on macOS and Linux. Background jobs with no port (a queue worker, a cron loop) get a pill named after their npm script, or after Claude's short description of the job, with the log their output goes to. Services that run outside Claude, such as Postgres or Redis from `brew services`, show too when the project lists them in `.claude/dev-servers.json`: `{"services": [{"name": "postgres", "port": 5432, "log": "/opt/homebrew/var/log/postgresql@16.log"}]}`. Their pill says `down` when nothing listens on the port; `x` never stops them.

| Key | Does |
|---|---|
| ↓ in an empty prompt | Select a server |
| ← / → | Move between servers |
| Enter | Open or close its log |
| x | Stop it straight away, with no confirmation |
| Ctrl + Q | Stop the server whose log is open |
| Esc | Close the log, then drop the selection |

## How it behaves

- **The repo's rules win.** A project's own `CLAUDE.md`, `AGENTS.md`, `.claude/rules/`, `.cursor/rules/` or `CONTRIBUTING.md` overrides these defaults: base branch, gate commands, push policy, conventions.
- **The gate never invents commands.** It runs what the repo already uses, reports missing tools instead of skipping them, and never weakens configs or uses `--no-verify`.
- **Asks before pushing** unless a repo's rules pre-approve it.
- **Routes every prompt.** The plugin's `UserPromptSubmit` hook adds a one-line routing reminder to each plain prompt (slash commands are skipped), so routing doesn't fade in long sessions. Turn it off with `/hooks` or by disabling the plugin.
- **Lean on purpose.** Process skills (brainstorming, plans, TDD) only run for real feature work, not for questions or small fixes.

## Make it yours

**For one project:** you don't need to edit this repo. Put the base branch, gate commands, extra review agents or push policy in that project's `CLAUDE.md`. The skills follow it over their own defaults.

**For everything you do:** fork it and change the skills.

1. Fork the repo, clone your fork, and edit the files in `plugins/workflows/skills/` and `plugins/workflows/agents/`.
2. Commit and push to your fork.
3. If you already installed the original, run `claude plugin marketplace remove claude-workflows` first.
4. Run `setup/install.sh` from your clone. It installs from the fork the clone came from.

To try edits before pushing, load them for one session with `claude --plugin-dir plugins/workflows`.

Keep anything private (company names, internal URLs, machine paths) in the project's own `CLAUDE.md`, not in a public fork.

## What the installer changes

- Plugins at user scope (`claude plugin marketplace add` / `install`).
- Symlinks (junctions on Windows) in `~/.claude/skills` (or `$CLAUDE_CONFIG_DIR/skills`) pointing to shallow clones in `~/.cache/claude-workflows-skills`.
- One marked block in `CLAUDE.md`, backed up before any change. Re-runs replace only that block. It imports `workflows.local.md`.
- With the `adhd` extra, an empty `.i-have-adhd-always` file in the same folder. It switches the plugin on; delete it to switch it off.
- `workflows.local.md` in the same folder, created with empty sections for your own additions and the three house rules. Setup adds the house rules once; after that, re-runs and plugin updates never touch the file.
- With `paste-preview` in Rex, a few marked lines in `~/.zshenv` (or your bash profile), backed up first.
- With `statusline`, the `statusLine` entry in `settings.json`, backed up first. It points at `setup/statusline.sh` in your clone, so pulling the repo updates it. A status line of your own is never replaced: the run says it kept yours and leaves this one out. `--remove statusline` takes out only a status line this setup wrote.
- The graphify CLI via `uv` or `pipx`.
- In `settings.json`, only this repo's marketplace entry: the `stable` branch it follows and your automatic updates answer. Backed up first.

It doesn't touch permissions or other settings. Every part of that list comes back out with `setup/install.sh --remove <names>`: it uninstalls the plugins and skill links you name, and with them the adhd switch, the Rex lines and the `CLAUDE.md` block, keeping a backup of each file it edits. Your `workflows.local.md` and anything outside the block stay. Full uninstall steps are at the end of [SETUP.md](SETUP.md).

## License

Everything in this repo is [MIT licensed](LICENSE), copyright faizan3165: use it, change it and share it, as long as you keep the copyright notice.

The skills listed under "Installed from their own repos" and the extras from other repos belong to their authors. None of them are copied here: the installer gets each one from its own repo, under its own license.
