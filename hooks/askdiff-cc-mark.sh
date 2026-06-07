#!/usr/bin/env bash
# PostToolUse(Edit|Write|MultiEdit) — 若 file_path 在 CC 当前 session 的 cwd 下, 标记一个 pending flag.
# Stop hook 会在 turn 结束时看到 flag, fire askdiff-cc.
# 设计目标: 极快, 副作用最小. 无匹配立即 exit 0.
set -e
input=$(cat)
fpath=$(printf '%s' "$input" | jq -r '.tool_input.file_path // ""' 2>/dev/null)
[ -z "$fpath" ] && exit 0

# 作用域: 默认 = CC session 的 cwd. 用 ASKDIFF_CC_SCOPE 环境变量覆盖 (冒号分隔多个).
sf="$HOME/.claude/sessions/$PPID.json"
[ -f "$sf" ] || exit 0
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

: > "/tmp/askdiff-cc-pending.$PPID"
exit 0
