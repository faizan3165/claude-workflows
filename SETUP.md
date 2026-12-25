# Setup instructions for Claude Code

You are setting up **claude-workflows** for the person you're working with. This is a conversation: they choose what goes in, you do the work.

- **Ask the questions in step 4 and wait for the answers**, even if all they said was "set it up". Don't answer for them. Only if they tell you to choose, use the options marked recommended and say what you picked.
- **They decide, you do the work.** Anything their choices need (updating Claude Code, installing a tool, editing a shell file, moving an old copy) goes in the plan in step 5, and you do it after their yes. Never hand them a command to run or a file to edit. The only things left to them are answers, passwords and restarting.
- Ask with the AskUserQuestion tool. If you don't have it, ask the same questions in chat as a short numbered list, then stop until they reply.
- Don't change permissions, hooks or settings beyond what the installer does. If a step fails, stop and show the error. Don't work around it with `sudo` or by editing settings by hand.

## 1. Check prerequisites

```bash
claude --version && git --version
command -v uv || command -v pipx || echo "no uv/pipx: install uv first if they pick graphify"
command -v lsof || echo "no lsof: install it first if they pick dev-servers"
command -v jq || echo "no jq: install it first if they pick the status line"
uname -s   # Darwin = macOS, MINGW or MSYS = Windows, Linux = Linux or WSL
echo "terminal: ${TERM_PROGRAM:-unknown} ${TERM:-}, shell: ${SHELL:-unknown}"
```

Something missing or too old is yours to fix once they've said yes in step 5, not a reason to leave a feature out: `claude update` for Claude Code older than 2.1.353, `brew install uv` for `uv` (without Homebrew, `curl -LsSf https://astral.sh/uv/install.sh | sh`), their package manager for `lsof`.

**On Windows** this needs Git for Windows: the installer and the routing reminder are bash scripts. If you only have PowerShell, or `bash` isn't found, put `winget install --id Git.Git -e` in the plan, and have them restart Claude Code before you go on. `uv` is `winget install --id astral-sh.uv -e` there, and `jq` is `winget install --id jqlang.jq -e`. In WSL, everything works as on Linux.

## 2. Get the repo (or update it). Use this exact path.

```bash
dir=${XDG_CACHE_HOME:-$HOME/.cache}/claude-workflows/repo
if [ -d "$dir/.git" ]; then git -C "$dir" fetch --depth 1 origin stable && git -C "$dir" checkout -B stable FETCH_HEAD; else git clone --depth 1 --branch stable https://github.com/faizan3165/claude-workflows "$dir"; fi
```

If you got this page from a web fetch, read `SETUP.md` again from that folder: a fetched page can be shortened. Read `setup/install.sh` too, before you run it.

## 3. Look at what they already have

Read only, change nothing:

```bash
echo "active profile: ${CLAUDE_CONFIG_DIR:-$HOME/.claude}"; ls -d "$HOME"/.claude*/
claude plugin list
ls "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills" 2>/dev/null || echo "no skills yet"
```

If `workflows@claude-workflows` is already there, go to "Updating or changing things later".

Then tell them in 2 or 3 lines what they get whatever they pick: plain requests get routed to the right workflow (each reply starts with a line like `Workflow: debug`), a full check before every PR, three house rules they can change (no AI credit, push back on ideas, short replies), and one marked block in their `CLAUDE.md`, which is backed up first.

## 4. Ask what they want

Ask these together, in one dialog. Leave out options they already have installed.

**Always-on mode** (pick one): "Should Claude work in a special mode all the time?"

| Option | What it means | Installer name |
|---|---|---|
| None (recommended) | Normal replies | |
| ADHD-friendly replies | Next action first, numbered steps, one next step at the end | `adhd` |
| Lazy senior dev | Smallest complete change, ends with what was skipped and the risks | `ponytail` |
| Both | | `adhd,ponytail` |

**Kinds of work** (pick any, or none): "Besides coding, what should it be good at?"

| Option | What it means | Installer name |
|---|---|---|
| App UI design | Designs, polishes and critiques screens, dashboards and forms | `impeccable,ui-ux-pro-max` |
| Landing pages | Builds marketing and company websites | `taste-skill` |
| Diagrams | Architecture, flow and sequence diagrams | `diagram-design` |
| Marketing | 50+ skills for copy, SEO, launches and pricing. Makes their skill list a lot longer | `marketing` |

**Coding helpers** (pick any, or none): "Which of these do you want for your code?"

| Option | What it means | Installer name |
|---|---|---|
| Process skills (recommended) | Step-by-step debugging, planning and test-first work (superpowers), plus code review and plan grilling (mattpocock) | `superpowers,mattpocock` |
| Security audit (recommended) | Checks code for security problems | `security-audit` |
| Codebase maps | Answers questions about big repos from a graph (graphify). Adds a short section to `~/.claude/CLAUDE.md` | `graphify` |

**Check my current setup** (yes or no): "Want me to check your current Claude Code setup first (rules, skills, hooks, profiles, secrets in config)? I walk you through what I find, and each change needs your yes and is backed up." Ask only if a `CLAUDE.md`, rules or skills already exist, and recommend yes then.

Then ask a second dialog. It always has the automatic updates and goodbye questions:

**Automatic updates** (yes or no): "Want updates to come in by themselves? Claude Code checks this repo a few minutes into a session, and a new version loads the next time you start it."

| Option | What it means | What you pass |
|---|---|---|
| Yes (recommended) | New versions of the workflows and mods arrive without asking. Each one has passed the tests on GitHub, but runs on their computer without them looking at it first | `--auto-update on` |
| No | Nothing changes until they ask you to update | `--auto-update off` |

It needs their own yes: use `off` if they told you to choose. It covers this repo's plugins only, not the `CLAUDE.md` block, the linked skills or most other plugins; those update when they ask you.

**Goodbye mode** (yes or no, just for fun): "Want Claude to close the session when you say goodbye? Say "let's log off" or "byebyeeee" (any number of e's): it wraps up, says bye, and the session closes itself 5 seconds later."

| Option | What it means | Installer name |
|---|---|---|
| Yes | Typing during those 5 seconds keeps the session open, and `claude --resume` brings a closed one back | `byebye` |
| No thanks | Sessions stay open until they close them | |

It closes their sessions, so it needs their own yes: leave it out if they told you to choose. It needs Claude Code 2.1.353 or newer.

**Terminal add-ons** (pick any, or none): "Want any of these in your terminal?" If they use Claude Code only in the desktop app or an editor, offer the status line alone: the other two need a terminal. Offer only what works on their system from step 1: all three on macOS and Linux, the server pills and the status line on WSL, and the status line alone on Windows.

| Option | What it means | Installer name |
|---|---|---|
| Image preview | Paste a screenshot and a large preview fills the chat area until they type or press Esc. macOS in Rex, Ghostty, kitty or iTerm2; Linux in Ghostty or kitty | `paste-preview` |
| Server pills | A coloured pill above the prompt for every server Claude starts in the background. Click one for its live log; `x` stops it straight away. macOS and Linux | `dev-servers` |
| Status line | Context used, the 5-hour limit with a bar and a reset countdown, the weekly limit as a percentage, the folder, the branch, the model and the profile. One line when the window is wide, two when it isn't, so it never wraps into a mess. Any terminal, any system, needs `jq` | `statusline` |

The first two need Claude Code 2.1.353 or newer, like goodbye mode; the status line works on any version and in the desktop app, so offer it even when the other two don't apply. It writes `statusLine` in their `settings.json`, backed up first, and it replaces a status line they already have: if `settings.json` already has one, say so and ask before putting it in. The narrow two-line form uses Nerd Font icons, so tell them to set `CLAUDE_WORKFLOWS_STATUSLINE_ICONS=0` if their terminal draws boxes. If `claude plugin list` shows either one from another source, only one of the two loads: put removing the old copy in the plan. Uninstall it if it's a plugin; if it's `@skills-dir`, move its folder from `skills/` to `backups/` in the config folder.

**If they picked image preview,** ask one more question, with the terminal from step 1 first: "Which terminal do you use Claude Code in?" (pick any). Pass the answers to the installer as `--terminal <names>`.

| Option | What you do | Name |
|---|---|---|
| Rex | The installer adds a few lines to their shell's startup file, because Claude Code doesn't draw images in Rex by itself. If it says it doesn't know their shell, add them yourself in that shell's syntax | `rex` |
| Ghostty | Nothing extra | `ghostty` |
| kitty | Nothing extra | `kitty` |
| iTerm2 (macOS) | Nothing extra. It needs iTerm2 3.5 or newer | `iterm` |
| Something else | Say that the preview can't draw there (Terminal, WezTerm, Warp and editor terminals included). Ask: install Ghostty for them (on macOS `brew install --cask ghostty`) and use it there, or leave the preview out? | `other` |

Ask if they use tmux. In iTerm2, say that the preview stays off inside tmux. In Ghostty or kitty, it needs tmux 3.3 or newer and two lines in `~/.tmux.conf`: `set -g allow-passthrough on` and `set -g focus-events on`. Put adding them in the plan, and only add them after their yes. On Linux, tell them that images that aren't PNG need ImageMagick, and that it's new there: nobody has tried it on a Linux desktop yet.

Add these to the same dialog if they apply. A dialog holds four questions, so put any that don't fit in a third one:
- **More than one Claude profile** in step 3: which one to install into.
- **They picked landing pages:** which design lead to use: taste-skill (recommended), hallmark (`hallmark` instead of `taste-skill`) or both.

## 5. Show the plan and get a yes

Every name in the tables goes into one of two lists: `--with` for what they picked, `--without` for what they didn't. Preview it:

```bash
bash "${XDG_CACHE_HOME:-$HOME/.cache}/claude-workflows/repo/setup/install.sh" --with <picked> --without <not picked> --dry-run
```

- Leave out a flag if its list is empty. The installer stops on a name it doesn't know.
- With `paste-preview`, add `--terminal <names>`.
- Add `--auto-update on` or `--auto-update off`, their answer from step 4.
- For another profile, put `CLAUDE_CONFIG_DIR=<folder>` in front. For the default `~/.claude` while another profile is active, put `env -u CLAUDE_CONFIG_DIR` in front.

Tell them in plain words what goes in, what stays out and what gets changed, including anything from step 1 you'll install or update. Ask "Go ahead, or change something?" and repeat until they say yes.

## 6. Audit, if they said yes to it

Follow `plugins/workflows/skills/audit-setup/SKILL.md` from the clone, and run its scan from there with `--clone`:

```bash
bash "${XDG_CACHE_HOME:-$HOME/.cache}/claude-workflows/repo/plugins/workflows/skills/audit-setup/scan.sh" --clone "${XDG_CACHE_HOME:-$HOME/.cache}/claude-workflows/repo"
```

Routing findings will say `NOT_INSTALLED_YET`; the next step fixes those. They can run the audit again any time with `/workflows:audit-setup`.

## 7. Install and verify

First do what the plan says about step 1: updates, missing tools, old copies. Then run the command from step 5 without `--dry-run`. Then check:

- `claude plugin list` shows `workflows@claude-workflows` and every plugin they picked, and none they declined (unless they had it before).
- The config's `skills/` folder has the skills they picked (`impeccable`, `ui-ux-pro-max`, `security-audit`, `graphify`).
- `CLAUDE.md` contains the `claude-workflows:start` block exactly once.
- Under "Automatic updates", the installer says they are on or off, as they chose. If it says it could not change them, set it with them in `/plugin`, Marketplaces, `claude-workflows`.
- With `adhd`: `.i-have-adhd-always` exists in the config folder. The plugin stays off without it.
- With `paste-preview` in Rex: `zsh -c 'TERM_PROGRAM=rex; . ~/.zshenv; echo $CLAUDE_CODE_FORCE_TERMINAL_IMAGES'` prints `1` (for bash, the same with the file the installer named).

## 8. Go over the house rules

The installer switched on three house rules for them, in `workflows.local.md` next to their `CLAUDE.md`:

- **No AI credit** in commits, PRs or other output.
- **Push back** on their ideas instead of just agreeing.
- **Short replies.**

Name all three, then ask in a dialog, and wait for the answer before you mention restarting: "These three house rules are on. Want to change anything?"

| Option | What you do |
|---|---|
| Keep all three (recommended) | Nothing |
| Turn some off | Ask which, then delete those lines. Keep the `## House rules` heading, so updates don't bring them back |
| Add my own | Ask what, then write each one under the heading that fits: House rules, Routing, Pre-PR gate, Design or Conventions |

Updates never change that section again. They can change it any time by asking you.

## 9. Tell them how to use it

Tell them to restart Claude Code (with `paste-preview` in Rex: open a new Rex tab and start it there, because old tabs don't have the setting) and talk in plain words, with 2 or 3 examples that fit what they picked:
- "why is the login test failing?" → debug workflow
- "add CSV export to the reports page" → build workflow
- "is this ready for a PR?" → full pre-PR gate
- "what could this break?" → every place that uses the change, by name
- "polish the settings screen" → design workflow
- "explain how this repo is put together" → codebase map
- "byebyeeee" → wraps up and closes the session (only with `byebye`)
- Paste a screenshot → a large preview; Esc closes it (only with `paste-preview`)
- "start the dev server" → a pill above the prompt; ↓ selects it, Enter opens its log (only with `dev-servers`)

Finish with what you left out, that they can add it any time by asking you, and that anything here can be taken back out again (`--remove`).

## Updating or changing things later

Run step 2, then the installer with `--update`. It updates what they have and never brings back something they declined. It ends with a list of what isn't installed: ask if they want any of it now. For `byebye`, ask the goodbye question from step 4: they haven't seen it yet, and the name alone doesn't say that it closes sessions. For `paste-preview` and `dev-servers`, ask the terminal add-ons question. If they already have `paste-preview`, ask which terminal they use and pass `--terminal`: that repairs a preview that never showed in Rex. If it says they were never asked about automatic updates, ask that question from step 4 and pass the answer with `--auto-update`. If it says the house rules were added, go over them as in step 8.

- **Add something:** `--update --with <names>`.
- **Automatic updates on or off:** `--update --auto-update on` or `off`, or `/plugin`, Marketplaces, `claude-workflows`.
- **Remove something:** run the installer with `--remove <names>`, using the same names as `--with` (plus `workflows` for this repo's own plugin). It uninstalls the plugin or takes out the skill link, and with it the adhd switch, the Rex lines in their shell startup file and the `CLAUDE.md` block. Their own `workflows.local.md` and anything outside the block stay. Preview it with `--dry-run` first and show them. `--without` only skips; it never uninstalls.

## Uninstalling

1. `claude plugin uninstall workflows@claude-workflows --scope user`. Do the same for any other plugins they no longer want. For `adhd`, also delete `.i-have-adhd-always` in the config folder (deleting only that file keeps the plugin but turns always-on off).
2. Remove the `impeccable`, `ui-ux-pro-max`, `security-audit` and `graphify` links from the config's `skills/` folder.
3. Delete the lines between `<!-- claude-workflows:start` and `<!-- claude-workflows:end -->` in `CLAUDE.md`, plus the `# graphify` section if graphify was installed. A `CLAUDE.md.bak.*` backup sits next to it.
4. Delete the lines from `# claude-workflows: lets Claude Code draw images in Rex` to `# claude-workflows: end` in `~/.zshenv` (or their bash profile), if they're there.
5. Delete `workflows.local.md` next to `CLAUDE.md` if they no longer want their additions, and `~/.claude-workflows-backups/` once they no longer need to undo an audit.
