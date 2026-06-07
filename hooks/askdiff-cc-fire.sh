#!/usr/bin/env bash
# Stop hook — turn 结束时, 若本 turn 改过作用域内的代码, 在后台 fire askdiff-cc.
# nohup + & 保证不阻塞下一轮提问. askdiff-cc.sh 内的 port reuse 让浏览器静默 refresh.
set -e
flag="/tmp/askdiff-cc-pending.$PPID"
[ -f "$flag" ] || exit 0
rm -f "$flag"
ASKDIFF_CC_PPID=$PPID nohup "$HOME/.claude/bin/askdiff-cc.sh" >/dev/null 2>&1 &
disown
exit 0
