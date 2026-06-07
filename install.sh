#!/usr/bin/env bash
# askdiff-cc 一键安装脚本
# Usage: ./install.sh
set -e

HERE="$(cd "$(dirname "$0")" && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

echo "═══════════════════════════════════════════════════════"
echo "  askdiff-cc 安装"
echo "═══════════════════════════════════════════════════════"
echo ""

# ---------- 1. 检查 prereq ----------
echo "[1/5] 检查环境依赖"
need() {
  command -v "$1" >/dev/null 2>&1 || { echo "  ❌ 缺少: $1"; exit 1; }
  echo "  ✅ $1"
}
need jq
need python3
need node
need npx
need git
echo ""

# ---------- 2. askdiff CLI 已装 ----------
echo "[2/5] 检查 askdiff CLI"
if ! npm list -g askdiff >/dev/null 2>&1 && ! ls "$HOME/.npm/_npx"/*/node_modules/askdiff >/dev/null 2>&1; then
  echo "  ⚠ 未检测到 askdiff. 首次运行 askdiff-cc 时 npx 会自动下载."
  echo "    (或者你现在主动装: npx -y askdiff install-skill --global)"
else
  echo "  ✅ askdiff 已存在"
fi
echo ""

# ---------- 3. 复制文件 ----------
echo "[3/5] 安装文件到 $CLAUDE_DIR"
mkdir -p "$CLAUDE_DIR/bin" "$CLAUDE_DIR/hooks" "$CLAUDE_DIR/skills/askdiff-cc"
cp "$HERE/bin/askdiff-cc.sh"          "$CLAUDE_DIR/bin/"
cp "$HERE/bin/askdiff-cc-sidecar.py"  "$CLAUDE_DIR/bin/"
cp "$HERE/bin/askdiff-cc-injected.js" "$CLAUDE_DIR/bin/"
cp "$HERE/hooks/askdiff-cc-presnap.sh" "$CLAUDE_DIR/hooks/"
cp "$HERE/hooks/askdiff-cc-mark.sh"    "$CLAUDE_DIR/hooks/"
cp "$HERE/hooks/askdiff-cc-fire.sh"    "$CLAUDE_DIR/hooks/"
cp "$HERE/hooks/askdiff-cc-cleanup.sh" "$CLAUDE_DIR/hooks/"
cp "$HERE/skills/askdiff-cc/SKILL.md"  "$CLAUDE_DIR/skills/askdiff-cc/"
chmod +x "$CLAUDE_DIR/bin/askdiff-cc.sh" \
         "$CLAUDE_DIR/bin/askdiff-cc-sidecar.py" \
         "$CLAUDE_DIR/hooks/askdiff-cc-"*.sh
echo "  ✅ 文件已就位"
echo ""

# ---------- 4. 注册 hooks 到 settings.json ----------
echo "[4/5] 注册 hooks 到 settings.json"
SETTINGS="$CLAUDE_DIR/settings.json"
if [ ! -f "$SETTINGS" ]; then
  echo '{"hooks":{}}' > "$SETTINGS"
fi
cp "$SETTINGS" "$SETTINGS.bak-askdiff-cc-$(date +%s)"

# 用 jq 幂等地加 4 个 hook 条目 (PreToolUse / PostToolUse / Stop / SessionEnd)
jq '
  .hooks = (.hooks // {})
  | .hooks.PreToolUse  = ((.hooks.PreToolUse  // []) | map(select((.hooks[0].command // "") | contains("askdiff-cc-presnap") | not)))
  | .hooks.PostToolUse = ((.hooks.PostToolUse // []) | map(select((.hooks[0].command // "") | contains("askdiff-cc-mark")    | not)))
  | .hooks.Stop        = ((.hooks.Stop        // []) | map(select((.hooks[0].command // "") | contains("askdiff-cc-fire")    | not)))
  | .hooks.SessionEnd  = ((.hooks.SessionEnd  // []) | map(select((.hooks[0].command // "") | contains("askdiff-cc-cleanup") | not)))
  | .hooks.PreToolUse  += [{matcher:"Edit|Write|MultiEdit", hooks:[{type:"command", command:"bash \"$HOME/.claude/hooks/askdiff-cc-presnap.sh\"", timeout:5}]}]
  | .hooks.PostToolUse += [{matcher:"Edit|Write|MultiEdit", hooks:[{type:"command", command:"bash \"$HOME/.claude/hooks/askdiff-cc-mark.sh\"",    timeout:5}]}]
  | .hooks.Stop        += [{                                hooks:[{type:"command", command:"bash \"$HOME/.claude/hooks/askdiff-cc-fire.sh\"",    timeout:5}]}]
  | .hooks.SessionEnd  += [{                                hooks:[{type:"command", command:"bash \"$HOME/.claude/hooks/askdiff-cc-cleanup.sh\"", timeout:5}]}]
' "$SETTINGS" > "$SETTINGS.new" && mv "$SETTINGS.new" "$SETTINGS"
chmod 600 "$SETTINGS"
echo "  ✅ 4 个 hook 已注册 (PreToolUse / PostToolUse / Stop / SessionEnd)"
echo ""

# ---------- 5. 提示 ----------
echo "[5/5] 完成"
echo ""
echo "═══════════════════════════════════════════════════════"
echo "  ✅ 安装完成"
echo "═══════════════════════════════════════════════════════"
echo ""
echo "下一步:"
echo "  1. 重启你的 Claude Code (新 hooks 需要 CC 重启加载 settings.json)"
echo "  2. 在 CC 里改一个文件 (会在 turn 结束后自动 fire askdiff UI)"
echo "  3. 或手动调: /askdiff-cc"
echo ""
echo "作用域:"
echo "  默认: CC session 的 cwd 下所有文件"
echo "  自定义: export ASKDIFF_CC_SCOPE=/path/A:/path/B (冒号分隔多个)"
echo ""
echo "回滚:"
echo "  rm -rf $CLAUDE_DIR/bin/askdiff-cc* $CLAUDE_DIR/hooks/askdiff-cc-* $CLAUDE_DIR/skills/askdiff-cc"
echo "  mv $SETTINGS.bak-askdiff-cc-* $SETTINGS"
echo ""
