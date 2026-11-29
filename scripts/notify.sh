#!/bin/sh
# The Ralph loop's `notify`: each message to the owner, sent by the telegram skill when it's installed.
send="$HOME/.claude/skills/telegram/send.sh"
[ -x "$send" ] && exec "$send" "$@"
exit 0
