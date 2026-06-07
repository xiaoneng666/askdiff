# Usage scenarios

[English](#english) · [中文](#中文)

---

<a name="english"></a>

## English

### Scenario 1: Solo CC session, single repo

You start CC in `~/work/myapp/` and ask it to do three things in three turns:

- Turn A: "Add a comment to `cmd/server/main.go`"
- Turn B: "Add a smoke test for the parser"
- Turn C: "Fix the lint warning in `internal/auth/middleware.go`"

After each turn, askdiff CLI auto-launches at `http://localhost:7837/`. The right-side panel shows:

```
📋 Pending review   3
[ search query or file... ]
● Live · git working tree
  realtime git diff HEAD · uncommitted state
─
#3  18:47:02  abc1234
   Fix the lint warning in internal/auth/middleware.go
   1 file · middleware.go

#2  18:32:11  abc1234
   Add a smoke test for the parser
   2 files · parser.go, parser_test.go

#1  18:21:05  abc1234
   Add a comment to cmd/server/main.go
   1 file · main.go
```

Click `#2` → the main diff area swaps to *just* parser turn's changes. Click `Live` to go back to the union view. Click ✕ on any entry to permanently remove it.

### Scenario 2: Review what got changed *before* a commit

You added all three turns above. You `git add -A && git commit -m "..."` in your terminal. `git diff HEAD` is now empty. `Live` in the sidebar correspondingly shows "No changes".

But `#1`, `#2`, `#3` are still there — because archives are snapshot text, not git refs. Click any one to review what you asked CC for *yesterday* (or last week, as long as you haven't deleted it).

### Scenario 3: Multi-repo parent directory

Your `cwd` is `~/work/` and inside it sit `repoA/`, `repoB/`, `repoC/` (each its own git repo). Native `/askdiff` fails — `~/work/` is not a git repo.

`askdiff-cc` walks each touched file up to its `.git`, runs per-repo `git diff HEAD`, rewrites paths with the subrepo prefix, and unions everything into one stream:

```
diff --git a/repoA/foo.go b/repoA/foo.go
...
diff --git a/repoB/bar.go b/repoB/bar.go
...
diff --git a/repoC/baz.go b/repoC/baz.go
...
```

The askdiff UI displays them as one logical diff, with the subrepo prefix as visual grouping.

### Scenario 4: Two CC sessions in parallel

You have CC #1 working in `~/work/myapp/` and CC #2 working in `~/notes/`. Each launches its own askdiff CLI on its own port (7837 / 7838) and its own sidecar (7937 / 7938). Two browser tabs, isolated history, no cross-pollination.

To explicitly attach to a different running session from the current one, use the manual slash command:

```
/askdiff-cc <name-substring-or-uuid-prefix>
```

Selectors:
- empty — current session (default)
- 8+ hex chars — UUID prefix lookup
- anything else — substring match against the `name` field of `~/.claude/sessions/*.json`

### Scenario 5: Search / filter

Sidebar header has a search box. Type any substring — it filters by both query text and changed-file paths in real time. Useful when you've accumulated 30+ archives across a day.

### Scenario 6: Variable highlight

Double-click any variable name in the diff area. All occurrences in the visible diff highlight (whole-word identifier match — won't false-positive on substrings). Press `Esc` or click elsewhere to clear.

### Scenario 7: In-browser chat

Click on a line range, type a question, press Enter — askdiff sends it to your CC session for context-aware answer.

A small badge (`Latest` / `#N`) is auto-prefixed to each chat header so you can later tell *which archive you were viewing* when you asked the question.

**Note on speed**: Chat invokes `claude -p --resume <sid>` under the hood. If your CC session jsonl is very large (multi-megabyte), the first token can take 7–15 seconds and cost real tokens. For complex back-and-forth, asking in your terminal CC directly is usually faster.

---

<a name="中文"></a>

## 中文

### 场景 1: 单 CC 会话, 单仓

你在 `~/work/myapp/` 起 CC, 让它连干三件事:

- Turn A: "给 `cmd/server/main.go` 加个注释"
- Turn B: "给 parser 加个 smoke test"
- Turn C: "修 `internal/auth/middleware.go` 的 lint 警告"

每个 turn 结束 askdiff CLI 自动起在 `http://localhost:7837/`, 右侧栏显示:

```
📋 Pending review   3
[ search query or file... ]
● Live · git working tree
  realtime git diff HEAD · uncommitted state
─
#3  18:47:02  abc1234
   修 internal/auth/middleware.go 的 lint 警告
   1 file · middleware.go

#2  18:32:11  abc1234
   给 parser 加个 smoke test
   2 files · parser.go, parser_test.go

#1  18:21:05  abc1234
   给 cmd/server/main.go 加个注释
   1 file · main.go
```

点 `#2` → 主区切到 parser 那一轮专属改动。点 `Live` 回到 union 视图。任意条目点 ✕ 永久删除。

### 场景 2: review commit **之前**改了啥

上面三轮 + `git add -A && git commit -m "..."`. 现在 `git diff HEAD` 是空, `Live` 也显示 "No changes"。

但 `#1` / `#2` / `#3` **依然在** — 因为 archive 是 snapshot 文本, 不是 git ref。点任意条仍可回看你**昨天**让 CC 干过的活 (只要没 ✕ 删, 一直在)。

### 场景 3: 多仓父目录

你 `cwd` 是 `~/work/` 里面挂 `repoA/` / `repoB/` / `repoC/` (各自独立 git 仓)。原生 `/askdiff` 跑不起 — `~/work/` 不是 git 仓。

`askdiff-cc` 给每个动过的文件向上找 `.git`, 分别在各自子仓跑 `git diff HEAD`, 然后用 sed 给路径加子仓前缀, union 进一份 diff stream:

```
diff --git a/repoA/foo.go b/repoA/foo.go
...
diff --git a/repoB/bar.go b/repoB/bar.go
...
diff --git a/repoC/baz.go b/repoC/baz.go
...
```

askdiff UI 看到的是一份 diff, 子仓前缀做视觉分组。

### 场景 4: 多 CC 会话并行

CC #1 在 `~/work/myapp/`, CC #2 在 `~/notes/`. 各自起独立 askdiff CLI (端口 7837 / 7838) + 独立 sidecar (7937 / 7938), 两个浏览器 tab 互不污染。

要从当前 session 主动看另一个 session 的 archive, 用手动命令:

```
/askdiff-cc <名字子串-或-UUID前缀>
```

selector:
- 空 — 当前 session (默认)
- 8+ hex — UUID 前缀
- 其他 — 对 `~/.claude/sessions/*.json` 里 `name` 字段做子串匹配

### 场景 5: 搜索 / 过滤

侧栏头部有 search box. 输任意子串实时按 query 文本和文件路径过滤。累积 30+ archive 时很有用。

### 场景 6: 变量高亮

主区双击任意变量名, 可见 diff 里所有出现都高亮 (整词 identifier 边界匹配, 不会误中子串)。`Esc` 或点别处清除。

### 场景 7: 浏览器内 chat

点行号选范围, 输问题, 按 Enter — askdiff 把它送给你的 CC session, 拿带上下文的回答。

每条 chat 头自动前置一个小徽章 (`Latest` / `#N`), 让你回头还能分辨**当时是在看哪个 archive 时问的这个问题**。

**速度提示**: chat 底层是 `claude -p --resume <sid>`. 如果 CC session jsonl 很大 (几 MB+), 首字 7-15 秒 + 烧 token. 复杂讨论建议直接在终端 CC 里问会快得多。
