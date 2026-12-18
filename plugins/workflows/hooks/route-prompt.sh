#!/usr/bin/env bash
# Slash commands already name their workflow, so they get no reminder.
prompt=$(jq -r '.prompt // ""' 2>/dev/null)
case "$prompt" in /*) exit 0 ;; esac
cat <<'JSON'
{"hookSpecificOutput":{"hookEventName":"UserPromptSubmit","additionalContext":"Routing: before acting, pick the workflow for this prompt with the workflows:router skill. Start your reply with one line naming it, e.g. \"Workflow: debug\". Follow-ups, approvals and quick questions still get a line (\"Workflow: answer\") but no heavy process. Repo rules win."}}
JSON
