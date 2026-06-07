#!/usr/bin/env bash
# PreToolUse(Edit|Write|MultiEdit) — turn 开头给本 turn 第一次动的每个作用域内文件存原貌快照.
# fire (Stop hook) 时, askdiff-cc.sh 用快照 vs 当前 → 得到 turn 真正的 delta.
# 不动业务, 失败静默 exit 0.
set -e
input=$(cat 2>/dev/null) || exit 0
fpath=$(printf '%s' "$input" | jq -r '.tool_input.file_path // ""' 2>/dev/null)
[ -z "$fpath" ] && exit 0

# CC session 解析 (ASKDIFF_CC_PPID 用于 launcher 把真 CC pid 透传过来)
cc_pid="${ASKDIFF_CC_PPID:-$PPID}"
sf="$HOME/.claude/sessions/$cc_pid.json"
[ -f "$sf" ] || exit 0
sid=$(sed -nE 's/.*"sessionId":"([^"]+)".*/\1/p' "$sf")
[ -z "$sid" ] && exit 0

# 作用域: 默认 = session cwd. ASKDIFF_CC_SCOPE 覆盖 (冒号分隔).
default_scope=$(sed -nE 's/.*"cwd":"([^"]+)".*/\1/p' "$sf")
scopes="${ASKDIFF_CC_SCOPE:-$default_scope}"
[ -z "$scopes" ] && exit 0
IFS=':' read -ra SCOPE_ARR <<< "$scopes"
matched=0
for scope in "${SCOPE_ARR[@]}"; do
  [ -z "$scope" ] && continue
  case "$fpath" in
    "$scope"/*) matched=1; break ;;
  esac
done
[ "$matched" = "1" ] || exit 0

snap_dir="/tmp/askdiff-cc-turnstart.$sid"
mkdir -p "$snap_dir"
key=$(printf '%s' "$fpath" | shasum | awk '{print $1}')
snap="$snap_dir/$key"
# 已快照本 turn 这个文件? skip (我们要的是 turn 起始态)
[ -f "$snap.meta" ] && exit 0

printf '%s\n' "$fpath" > "$snap.meta"
if [ -f "$fpath" ]; then
  cp "$fpath" "$snap" 2>/dev/null || true
else
  : > "$snap"   # 空文件表示 "原本不存在" (Write 创建新文件场景)
fi
exit 0
