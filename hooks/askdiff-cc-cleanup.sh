#!/usr/bin/env bash
# SessionEnd hook — CC 退出时, 清掉本会话对应的 askdiff CLI 孤儿 + tmp 文件.
# 只动本会话的, 不碰其他并行会话.
set -e

session_file="$HOME/.claude/sessions/$PPID.json"
[ -f "$session_file" ] || exit 0   # 找不到 manifest 就静默退出

sid=$(sed -nE 's/.*"sessionId":"([^"]+)".*/\1/p' "$session_file")
[ -z "$sid" ] && exit 0

pid_file="/tmp/askdiff-cc.$sid.pid"
log_file="/tmp/askdiff-cc.$sid.log"
diff_file="/tmp/askdiff-cc-diff.$sid"
current_file="/tmp/askdiff-cc-current.$sid"
history_dir="/tmp/askdiff-cc-history.$sid"
mark_file="/tmp/askdiff-cc-pending.$PPID"
sidecar_pid_file="/tmp/askdiff-cc-sidecar.$sid.pid"
sidecar_log="/tmp/askdiff-cc-sidecar.$sid.log"

# 杀 askdiff CLI
if [ -f "$pid_file" ]; then
  read -r askdiff_pid _ < "$pid_file" 2>/dev/null
  [ -n "$askdiff_pid" ] && kill "$askdiff_pid" 2>/dev/null || true
fi

# 杀 sidecar
if [ -f "$sidecar_pid_file" ]; then
  read -r sc_pid _ < "$sidecar_pid_file" 2>/dev/null
  [ -n "$sc_pid" ] && kill "$sc_pid" 2>/dev/null || true
fi

rm -f "$pid_file" "$log_file" "$diff_file" "$current_file" "$mark_file" \
      "$sidecar_pid_file" "$sidecar_log" 2>/dev/null || true
# history_dir 不删 — 用户的 review 队列必须跨 session 退出/resume 持久存在.
# 也清掉 turnstart snapshots (turn 没跑完就退出 → snap 已无意义)
rm -rf "/tmp/askdiff-cc-turnstart.$sid" 2>/dev/null || true
exit 0
