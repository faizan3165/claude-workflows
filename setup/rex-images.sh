# claude-workflows: lets Claude Code draw images in Rex. It only trusts terminal names it knows (anthropics/claude-code#112838), and checks once, at startup.
if [ "${TERM_PROGRAM:-}" = rex ]; then
  export CLAUDE_CODE_FORCE_TERMINAL_IMAGES=1
  export CLAUDE_CODE_IMAGE_THUMBNAILS=0
else
  unset CLAUDE_CODE_FORCE_TERMINAL_IMAGES CLAUDE_CODE_IMAGE_THUMBNAILS
fi
# claude-workflows: end
