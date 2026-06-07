#!/usr/bin/env zsh
# askdiff-cc: 按 Claude Code 会话过滤的 askdiff launcher
# 用法: askdiff-cc.sh [<selector>]
#   selector 空      → 调用方会话 (默认)
#   selector 8+ hex  → UUID 前缀 (live + closed)
#   selector 其他    → name 子串 (live only)
# 退出码:
#   0 = 成功 launch
#   1 = 错误 (stderr 有说明)
#   2 = 歧义 (stderr 有 AMBIGUOUS: + CANDIDATE: 行, 由 SKILL.md 处理 AskUserQuestion)
set -e
selector="${1-}"

CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
sessions_dir="$CLAUDE_DIR/sessions"
projects_root="$CLAUDE_DIR/projects"

# ---------- Step 1: 解析调用方会话 ----------
# 优先从 SKILL.md/hook 注入的 ASKDIFF_CC_PPID 拿 CC pid; 兜底用 $PPID
# (脚本被 bash 包了一层, 直接 $PPID 是中间壳, 找不到 CC 的 manifest)
cc_pid="${ASKDIFF_CC_PPID:-$PPID}"
session_file="$sessions_dir/$cc_pid.json"
my_session=""
my_cwd="$PWD"
my_name=""
if [ -f "$session_file" ]; then
  my_session=$(sed -nE 's/.*"sessionId":"([^"]+)".*/\1/p' "$session_file")
  c=$(sed -nE 's/.*"cwd":"([^"]+)".*/\1/p' "$session_file")
  [ -n "$c" ] && my_cwd="$c"
  my_name=$(sed -nE 's/.*"name":"([^"]+)".*/\1/p' "$session_file")
fi

target_session="$my_session"
target_name="${my_name:-(invoking)}"
target_cwd="$my_cwd"

# ---------- Step 2: 应用 selector (若给) ----------
if [ -n "$selector" ]; then
  if echo "$selector" | grep -qE '^[0-9a-f]{8,}$'; then
    # UUID 前缀: 先 live
    hit=""
    for f in "$sessions_dir"/*.json; do
      [ -f "$f" ] || continue
      if grep -q "\"sessionId\":\"${selector}" "$f"; then
        hit="$f"; break
      fi
    done
    if [ -n "$hit" ]; then
      target_session=$(sed -nE 's/.*"sessionId":"([^"]+)".*/\1/p' "$hit")
      n=$(sed -nE 's/.*"name":"([^"]+)".*/\1/p' "$hit")
      [ -n "$n" ] && target_name="$n"
      c=$(sed -nE 's/.*"cwd":"([^"]+)".*/\1/p' "$hit")
      [ -n "$c" ] && target_cwd="$c"
    else
      # closed: 搜 projects 下 jsonl
      matches=()
      while IFS= read -r f; do
        [ -n "$f" ] && matches+=("$f")
      done < <(find "$projects_root" -maxdepth 2 -name "${selector}*.jsonl" -type f 2>/dev/null)
      case ${#matches[@]} in
        1)
          for f in "${matches[@]}"; do
            target_session=$(basename "$f" .jsonl)
            pkey=$(basename "$(dirname "$f")")
            target_cwd=$(echo "/${pkey#-}" | tr '-' '/')
            target_name="(closed)"
          done ;;
        0)
          echo "ERROR: no session matches UUID prefix '$selector'" >&2
          exit 1 ;;
        *)
          echo "AMBIGUOUS:UUID:$selector" >&2
          for f in "${matches[@]}"; do
            uid=$(basename "$f" .jsonl)
            pkey=$(basename "$(dirname "$f")")
            cwd_d=$(echo "/${pkey#-}" | tr '-' '/')
            echo "CANDIDATE:$uid|(closed)|$cwd_d" >&2
          done
          exit 2 ;;
      esac
    fi
  else
    # name 子串
    hits=()
    for f in "$sessions_dir"/*.json; do
      [ -f "$f" ] || continue
      if grep -q "\"name\":\"[^\"]*${selector}" "$f"; then
        sid=$(sed -nE 's/.*"sessionId":"([^"]+)".*/\1/p' "$f")
        nm=$(sed -nE 's/.*"name":"([^"]+)".*/\1/p' "$f")
        cw=$(sed -nE 's/.*"cwd":"([^"]+)".*/\1/p' "$f")
        hits+=("$sid|$nm|$cw")
      fi
    done
    case ${#hits[@]} in
      0)
        echo "ERROR: no live session whose name contains '$selector'" >&2
        exit 1 ;;
      1)
        IFS='|' read -r target_session target_name target_cwd <<< "${hits[1]:-${hits[0]}}"
        ;;
      *)
        echo "AMBIGUOUS:NAME:$selector" >&2
        for h in "${hits[@]}"; do echo "CANDIDATE:$h" >&2; done
        exit 2 ;;
    esac
  fi
fi

# ---------- Step 3: 找 jsonl ----------
project_key=$(echo "$target_cwd" | tr '/' '-')
jsonl="$projects_root/$project_key/$target_session.jsonl"
if [ ! -f "$jsonl" ]; then
  alt=$(find "$projects_root" -maxdepth 2 -name "${target_session}.jsonl" -type f 2>/dev/null | head -1)
  if [ -n "$alt" ]; then
    jsonl="$alt"
    pkey=$(basename "$(dirname "$alt")")
    target_cwd=$(echo "/${pkey#-}" | tr '-' '/')
  else
    echo "ERROR: jsonl not found for $target_session" >&2
    exit 1
  fi
fi

# ---------- Step 4: 抽 Edit/Write/MultiEdit 的 file_path ----------
if command -v jq >/dev/null 2>&1; then
  files=$(jq -r '
    select(.type == "assistant")
    | (.message.content // [])[]
    | select(.type == "tool_use" and (.name == "Edit" or .name == "Write" or .name == "MultiEdit" or .name == "NotebookEdit"))
    | .input.file_path' "$jsonl" 2>/dev/null | sort -u)
else
  files=$(grep -oE '"name":"(Edit|Write|MultiEdit|NotebookEdit)","input":\{[^}]*"file_path":"[^"]+"' "$jsonl" 2>/dev/null \
    | sed -nE 's/.*"file_path":"([^"]+)".*/\1/p' | sort -u)
fi

# ---------- Step 5: 多仓 diff + 路径前缀 ----------
suffix="${my_session:-pid-$$}"
# active_file = askdiff CLI 监听的文件 (即"当前展示")
# current_file = 最新一次 fire 的快照, sidebar 的 "Latest" 指它
# history_dir + index_file = 归档 + 元数据 (sidecar 操作)
active_file="/tmp/askdiff-cc-diff.$suffix"
current_file="/tmp/askdiff-cc-current.$suffix"
history_dir="/tmp/askdiff-cc-history.$suffix"
index_file="$history_dir/index.json"
mkdir -p "$history_dir"
[ -f "$index_file" ] || echo "[]" > "$index_file"

# 新 diff 先写 tmp, 跟 current_file 对比, 不同再 archive
new_diff="$history_dir/.staging.diff"
diff_file="$new_diff"
tmp=$(mktemp -d)
trap "rm -rf $tmp" EXIT

echo "$files" | while IFS= read -r f; do
  [ -z "$f" ] && continue
  d=$(dirname "$f")
  while [ "$d" != "/" ] && [ "$d" != "." ]; do
    if [ -d "$d/.git" ]; then
      key=$(echo "$d" | shasum | awk '{print $1}')
      echo "$d" > "$tmp/$key.repo"
      echo "$f" >> "$tmp/$key.list"
      break
    fi
    d=$(dirname "$d")
  done
done

: > "$diff_file"
for repo_meta in "$tmp"/*.repo; do
  [ -f "$repo_meta" ] || continue
  repo=$(cat "$repo_meta")
  list="${repo_meta%.repo}.list"
  rel="${repo#$target_cwd/}"
  [ "$rel" = "$repo" ] && rel=""
  rel_prefix=""; [ -n "$rel" ] && rel_prefix="${rel}/"

  rel_files=()
  while IFS= read -r f; do
    rel_files+=("${f#$repo/}")
  done < "$list"

  # LC_ALL=C 让 BSD sed 按字节处理 — binary 文件 diff 含非 UTF-8 字节会让默认 locale 报 illegal byte sequence.
  git -C "$repo" diff HEAD --no-color -- "${rel_files[@]}" 2>/dev/null \
    | LC_ALL=C sed -E "s#^(diff --git )a/#\1a/${rel_prefix}#; s#^(diff --git .* )b/#\1b/${rel_prefix}#; s#^--- a/#--- a/${rel_prefix}#; s#^\+\+\+ b/#+++ b/${rel_prefix}#; s#^(rename from )#\1${rel_prefix}#; s#^(rename to )#\1${rel_prefix}#; s#^(Binary files )a/#\1a/${rel_prefix}#; s#(Binary files .* )b/#\1b/${rel_prefix}#" \
    >> "$diff_file"

  for f in "${rel_files[@]}"; do
    if git -C "$repo" ls-files --others --exclude-standard --error-unmatch -- "$f" >/dev/null 2>&1; then
      git -C "$repo" diff --no-index --no-color -- /dev/null "$f" 2>/dev/null \
        | LC_ALL=C sed -E "s#^(diff --git )a/#\1a/${rel_prefix}#; s#^(diff --git .* )b/#\1b/${rel_prefix}#; s#^\+\+\+ b/#+++ b/${rel_prefix}#" \
        >> "$diff_file"
    fi
  done
done

# ---------- Step 5.5: snapshot-based per-turn delta → 永久 archive ----------
# 设计:
#   - PreToolUse hook 在 turn 开头给每个动过的作用域内文件存原貌到 /tmp/askdiff-cc-turnstart.<sid>/
#   - 这一步: 对每个 snapshot, diff snapshot vs 现在文件内容 → 那就是本 turn 真实的 delta
#   - 这份 delta 永久 archive (跟 git commit/reset 无关, 因为存的是当时真实 diff 文本)
#   - 用户不删它就一直在 (FIFO 50 上限做兜底)
#   - current_file (累积 HEAD 视图) 单独维持, 仅给 Latest pin 用

snap_dir="/tmp/askdiff-cc-turnstart.$suffix"
staging_archive="$history_dir/.staging-archive.diff"
: > "$staging_archive"

if [ -d "$snap_dir" ]; then
  for meta in "$snap_dir"/*.meta; do
    [ -f "$meta" ] || continue
    fp=$(cat "$meta")
    key=$(basename "$meta" .meta)
    snap="$snap_dir/$key"
    # 展示用相对路径
    rel="${fp#$target_cwd/}"
    [ "$rel" = "$fp" ] && rel="$fp"   # 兜底用绝对路径

    if [ -f "$fp" ]; then
      if [ -s "$snap" ]; then
        # 修改: snap (turn 开头原貌) vs fp (现在内容)
        git diff --no-index --no-color "$snap" "$fp" 2>/dev/null \
          | LC_ALL=C sed -E "s#^(diff --git )a/[^ ]+ b/.*#\1a/${rel} b/${rel}#; s#^--- .*#--- a/${rel}#; s#^\+\+\+ .*#+++ b/${rel}#" \
          >> "$staging_archive"
      else
        # 新建 (snap 是空标记): /dev/null → 现在文件
        git diff --no-index --no-color /dev/null "$fp" 2>/dev/null \
          | LC_ALL=C sed -E "s#^(diff --git )a/dev/null b/.*#\1a/dev/null b/${rel}#; s#^\+\+\+ .*#+++ b/${rel}#" \
          >> "$staging_archive"
      fi
    else
      # 删除: 原本有 → 现在没了
      if [ -s "$snap" ]; then
        git diff --no-index --no-color "$snap" /dev/null 2>/dev/null \
          | LC_ALL=C sed -E "s#^(diff --git )a/[^ ]+ b/dev/null#\1a/${rel} b/dev/null#; s#^--- .*#--- a/${rel}#" \
          >> "$staging_archive"
      fi
    fi
  done
  # 清掉 snapshots, 下个 turn 重新捕获
  rm -rf "$snap_dir"
fi

# 用户停在 latest 视图? (fire 完是否把 active 同步到新 current)
was_on_latest=1
if [ -f "$active_file" ] && [ -f "$current_file" ]; then
  cmp -s "$active_file" "$current_file" || was_on_latest=0
fi

# 永久 archive 本 turn delta (非空才存)
if [ -s "$staging_archive" ]; then
  next_seq=$(jq 'map(.seq) | (max // 0) + 1' "$index_file" 2>/dev/null)
  [ -z "$next_seq" ] && next_seq=1
  archive_path=$(printf '%s/%04d.diff' "$history_dir" "$next_seq")
  mv "$staging_archive" "$archive_path"
  n=$(grep -c '^diff --git ' "$archive_path" 2>/dev/null || echo 0)
  ts=$(date +"%H:%M:%S")
  head_sha=$(git -C "$target_cwd" rev-parse --short HEAD 2>/dev/null || echo "")
  preview=$(grep '^diff --git ' "$archive_path" | head -3 \
    | sed -E 's#^diff --git a/([^ ]+) .*#\1#' | tr '\n' ',' | sed 's/,$//')
  [ -z "$preview" ] && preview="(no files)"

  # 抽取触发这个 turn 的最近一条 user query (handles string + array content)
  query=""
  if command -v jq >/dev/null 2>&1 && [ -f "$jsonl" ]; then
    query=$(tail -n 2000 "$jsonl" 2>/dev/null | jq -sr '
      [.[] | select(.type == "user" and ((.message.role // "user") == "user"))
           | (.message.content
               | if type == "string" then .
                 elif type == "array" then ([.[] | select(.type == "text") | .text] | join(" "))
                 else "" end)]
      | map(select(. != null and length > 0))
      | .[-1] // ""
    ' 2>/dev/null \
      | head -c 240 \
      | tr '\n\r\t' '   ' \
      | sed -E 's/[[:space:]]+/ /g; s/^[[:space:]]//; s/[[:space:]]$//')
  fi
  # FIFO 50: 兜底删最早
  total=$(jq 'length' "$index_file")
  if [ "$total" -ge 50 ]; then
    drop_seq=$(jq -r '.[0].seq' "$index_file")
    rm -f "$(printf '%s/%04d.diff' "$history_dir" "$drop_seq")"
    jq 'del(.[0])' "$index_file" > "$index_file.tmp" && mv "$index_file.tmp" "$index_file"
  fi
  jq --argjson seq "$next_seq" --arg ts "$ts" --argjson n "$n" \
     --arg preview "$preview" --arg sha "$head_sha" --arg query "$query" \
     '. + [{seq:$seq, ts:$ts, files:$n, label:$preview, sha:$sha, query:$query}]' \
     "$index_file" > "$index_file.tmp" && mv "$index_file.tmp" "$index_file"
fi
rm -f "$staging_archive"

# current_file 更新为 (本 fire 的累积 HEAD 视图 = new_diff 结果)
cp "$new_diff" "$current_file"
# 同步 active (只在用户停在 latest 时)
if [ "$was_on_latest" = "1" ]; then
  cp "$new_diff" "$active_file"
  touch "$active_file"
fi
rm -f "$new_diff"
diff_file="$active_file"

# ---------- Step 6: label ----------
short=$(echo "$target_session" | cut -c1-8)
label="$target_name · $short"
[ -z "$files" ] && label="$label (no Edit/Write)"
label=$(echo "$label" | cut -c1-50)

# ---------- Step 6.5: UI patch (Enter + sidebar) ----------
# 改用 marker id "askdiff-cc-ui-patch" (跟 v1 enter-only patch id 不同 → 自动升级).
# 把外部 JS 文件内容 inline 到 <script> 里, 不依赖 sidecar 提供 JS 资源 (避免 CORS / 跨域问题).
patch_ui() {
  local js_src="$HOME/.claude/bin/askdiff-cc-injected.js"
  [ -f "$js_src" ] || return 0
  local marker="askdiff-cc-ui-patch"
  local ui_dir
  while IFS= read -r ui_dir; do
    local html="$ui_dir/index.html"
    [ -f "$html" ] || continue
    # 比对磁盘 JS 内容: 如果已注入的 JS 跟 askdiff-cc-injected.js 字节级一致就跳;
    # 否则即便 marker 在,也强制重打 (JS 源码更新场景)
    if grep -q "id=\"$marker\"" "$html" 2>/dev/null; then
      local injected=$(awk "/<script id=\"$marker\">/,/<\/script>/" "$html" | sed -e "1d;\$d")
      local source=$(cat "$js_src")
      if [ "$injected" = "$source" ]; then
        continue
      fi
    fi
    [ -f "$html.bak-askdiff-cc" ] || cp "$html" "$html.bak-askdiff-cc"
    # 删旧 patch (如果有)
    # 删整个 <script id="askdiff-cc-...">...</script> 块 (不只是起始行) — 否则旧 body 会残留
    awk '
      /<script id="askdiff-cc-(enter|ui)-patch">/ { in_block = 1; next }
      in_block && /<\/script>/ { in_block = 0; next }
      !in_block { print }
    ' "$html" > "$html.cleaned" && mv "$html.cleaned" "$html"
    rm -f "$html.delpatch" 2>/dev/null
    # 注入新 patch (inline JS content)
    local tmp_html="$html.tmp"
    awk -v js_file="$js_src" -v marker="$marker" '
      /<\/body>/ {
        printf("<script id=\"%s\">\n", marker);
        while ((getline line < js_file) > 0) print line;
        close(js_file);
        print "</script>";
      }
      { print }
    ' "$html" > "$tmp_html" && mv "$tmp_html" "$html"
  done < <(find "$HOME/.npm/_npx" -path "*/node_modules/askdiff/dist/ui" -type d 2>/dev/null)
}
patch_ui

# 也 patch askdiff CLI bundle 里的 CSP — 默认只允许 ws://localhost:*,
# 我们的 sidecar 走 http,得加 http loopback. 幂等. 升级覆盖也自愈.
patch_csp() {
  local js_file
  while IFS= read -r js_file; do
    [ -f "$js_file" ] || continue
    grep -q "connect-src ws://localhost:\* wss://localhost:\* http://localhost" "$js_file" 2>/dev/null && continue
    [ -f "$js_file.bak-askdiff-cc" ] || cp "$js_file" "$js_file.bak-askdiff-cc"
    sed -i.tmp 's|connect-src ws://localhost:\* wss://localhost:\*|connect-src ws://localhost:* wss://localhost:* http://localhost:* http://127.0.0.1:*|g' "$js_file"
    rm -f "$js_file.tmp"
  done < <(find "$HOME/.npm/_npx" -path "*/node_modules/askdiff/dist/index.js" -type f 2>/dev/null)
}
patch_csp

# ---------- Step 7: launch askdiff CLI ----------
ASKDIFF_VERSION="0.3.3"
log_file="/tmp/askdiff-cc.$suffix.log"
pid_file="/tmp/askdiff-cc.$suffix.pid"

saved_port=""
had_browser=0
if [ -f "$pid_file" ]; then
  read -r old_pid saved_port < "$pid_file" 2>/dev/null
  if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
    # 杀老进程之前先看浏览器 tab 还在不在 (ESTABLISHED WS 连接 > 0 → 还在)
    if [ -n "$saved_port" ]; then
      ws=$(lsof -iTCP:"$saved_port" -sTCP:ESTABLISHED 2>/dev/null | tail -n +2 | wc -l | xargs)
      [ "${ws:-0}" -gt 0 ] && had_browser=1
    fi
    kill "$old_pid" 2>/dev/null
    if [ -n "$saved_port" ]; then
      for _ in $(seq 1 20); do
        lsof -iTCP:"$saved_port" -sTCP:LISTEN -t >/dev/null 2>&1 || break
        sleep 0.1
      done
    fi
  fi
  rm -f "$pid_file"
fi

# zsh: unquoted $var 不自动分词, 必须用 array 传
port_args=(--no-open)
[ -n "$saved_port" ] && port_args+=(--port "$saved_port")

cd "$target_cwd"
set +e
ASKDIFF_SESSION_ID="$target_session" \
  ASKDIFF_PROJECT_CWD="$target_cwd" \
  ASKDIFF_DIFF_FILE="$diff_file" \
  ASKDIFF_DIFF_LABEL="$label" \
  ASKDIFF_DIFF_VOLATILE=1 \
  ASKDIFF_SKIP_UPDATE_CHECK=1 \
  nohup npx -y askdiff@"$ASKDIFF_VERSION" "${port_args[@]}" > "$log_file" 2>&1 &
new_pid=$!
disown

for _ in $(seq 1 60); do
  command grep -q "listening on" "$log_file" 2>/dev/null && break
  sleep 0.25
done

port=$(sed -nE 's|.*listening on http://localhost:([0-9]+).*|\1|p' "$log_file" | head -1)
[ -z "$port" ] && port=7837

# ---------- Step 7.5: 启动 sidecar (端口 = askdiff CLI 端口 + 100, sidebar JS 用这个约定) ----------
sidecar_port=$((port + 100))
sidecar_pid_file="/tmp/askdiff-cc-sidecar.$suffix.pid"
sidecar_log="/tmp/askdiff-cc-sidecar.$suffix.log"
sidecar_pid=""
# 如果上次的 sidecar 还活着且端口对得上 → 复用
if [ -f "$sidecar_pid_file" ]; then
  read -r old_sc_pid old_sc_port < "$sidecar_pid_file" 2>/dev/null
  if [ -n "$old_sc_pid" ] && kill -0 "$old_sc_pid" 2>/dev/null && [ "$old_sc_port" = "$sidecar_port" ]; then
    sidecar_pid="$old_sc_pid"
  else
    [ -n "$old_sc_pid" ] && kill "$old_sc_pid" 2>/dev/null
  fi
fi
if [ -z "$sidecar_pid" ]; then
  SIDECAR_PORT="$sidecar_port" \
    SIDECAR_SID="$suffix" \
    SIDECAR_ACTIVE_FILE="$active_file" \
    SIDECAR_CURRENT_FILE="$current_file" \
    SIDECAR_HISTORY_DIR="$history_dir" \
    SIDECAR_INDEX_FILE="$index_file" \
    nohup python3 "$HOME/.claude/bin/askdiff-cc-sidecar.py" > "$sidecar_log" 2>&1 &
  sidecar_pid=$!
  disown
  echo "$sidecar_pid $sidecar_port" > "$sidecar_pid_file"
fi

echo "$new_pid $port" > "$pid_file"

url="http://localhost:$port/"
# 开窗条件: 上次没有活的浏览器 tab. 包括: 首次启动 (无 saved_port) / 浏览器被关掉了
if [ -z "$saved_port" ] || [ "$had_browser" = "0" ]; then
  # open -g: 后台打开/刷新, 不抢焦点 — IDE 仍是焦点, 用户主动 Cmd+Tab 切过去看
  (open -g "$url" >/dev/null 2>&1 || xdg-open "$url" >/dev/null 2>&1) &
fi

n_files=$(printf '%s\n' "$files" | grep -c .)
echo "UI: $url"
echo "Session: $target_name ($short)"
echo "Files: $n_files touched"
[ -n "$saved_port" ] && echo "(refreshed in place)"
exit 0
