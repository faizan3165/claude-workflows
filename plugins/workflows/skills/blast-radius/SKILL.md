---
name: blast-radius
description: Finds everything a change can break outside the lines it touches - every caller, importer, endpoint client, table reader, config or event consumer, by name - and ranks what could go wrong and how it would fail. Works on a change already made or one still being planned. Use for "what could this break", "blast radius", "ripple effect", "impact of this change", "who uses this", "is it safe to change, rename or remove X", and as the blast radius step of workflows:pre-pr.
---

# Blast radius

Regressions usually live in the callers, not the diff. This reports; it never edits.

## Levels

- **short**: the steps below, done yourself, for shared code only. Used by `workflows:pre-pr` quick. If nothing shared changed, say "nothing shared changed" and stop.
- **full**: the default. When shared code changes, also send an `Explore` agent to list every consumer of each changed symbol, endpoint or table by name, and compare its list with yours.

## Steps

1. **What changes.** For a change already made, read the diff against the base branch plus uncommitted and untracked files. For a planned one, use the symbols, endpoints, tables or files the person named. List each thing whose behaviour, signature, name, shape or default changes, or that goes away.
2. **What is shared.** It's shared if anything outside the changed lines can reach it: exported functions, types and components, endpoints, database tables and columns, events and queue messages, config keys, env vars, CLI flags, file formats, global styles and design tokens.
3. **Who uses it.** Search the whole repo for each shared thing, tests and docs included, not just the changed folder. If `graphify-out/graph.json` exists, also run `graphify affected "<symbol>"`; it can be stale, so it adds to the search and never replaces it. Then look where a plain search misses:
   - re-exports, aliases and names built from strings
   - routes called by URL, from another app or service
   - raw SQL, migrations, jobs and scripts
   - saved data, caches and queued messages written in the old shape
   - released clients that can't update at the same time, such as mobile apps
4. **Open each user** and check it against the new behaviour. A match in a search is not proof either way.

## Report

1. **What changes**, and which parts are shared.
2. **Who uses them**, by name, with file:line. Mark each: fine, breaks, or not checked.
3. **What could break**, ranked, with how it would fail. "Low risk" is not an answer.
4. **What is not affected**, and how you know.
5. **What passes now but could get worse**: unbounded growth, a query that slows down at scale. (full)
6. **What you can't see from here**: other repos, outside clients, production data. Name them, so "no users found" is never read as "no users".

For the short level, give 1 to 3 and 6 in a few lines.
