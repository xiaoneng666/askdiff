# Design

[English](#english) · [中文](#中文)

---

<a name="english"></a>

## English

### Architecture overview

```
┌────────────────────────────────────────────────────────────────────┐
│                         Claude Code (TUI)                           │
└─────────────────────────────────┬──────────────────────────────────┘
                                  │ PreToolUse / PostToolUse / Stop /
                                  │ SessionEnd  (matcher: Edit|Write|MultiEdit)
                  ┌───────────────┼───────────────────────────┐
                  ▼               ▼                           ▼
        ┌──────────────┐  ┌──────────────┐  ┌──────────────────────┐
        │ presnap.sh   │  │ mark.sh      │  │ fire.sh / cleanup.sh │
        │ (per-edit)   │  │ (per-edit)   │  │ (per-turn)           │
        └──────┬───────┘  └──────┬───────┘  └──────┬───────────────┘
               │                 │                  │
               │ snapshot        │ pending flag     │ start askdiff-cc.sh
               ▼                 ▼                  ▼
        /tmp/askdiff-cc-       /tmp/askdiff-cc-    askdiff-cc.sh
        turnstart.<sid>/       pending.<pid>       (orchestrator)
               │                                     │
               └─────────── consumed by ─────────────┘
                                  │
                                  ▼
                ┌──────────────────────────────────┐
                │ 1. Resolve target CC session     │
                │ 2. Read its jsonl                │
                │ 3. Per-snapshot diff (real delta)│
                │ 4. Archive + index.json         │
                │ 5. Spawn askdiff CLI on port N   │
                │ 6. Spawn HTTP sidecar on N+100   │
                │ 7. Patch askdiff UI (idempotent) │
                └──────────────┬───────────────────┘
                               │
              ┌────────────────┼──────────────────┐
              ▼                ▼                  ▼
       ┌──────────────┐  ┌──────────────┐  ┌──────────────┐
       │ askdiff CLI  │  │ Browser tab  │  │ Python       │
       │ (Node)       │◄─┤ (auto-opens) ├──┤ sidecar.py   │
       │ port 7837    │  │              │  │ port 7937    │
       │ + CSP patch  │  │ + injected JS│  │ dual-stack   │
       │ + WS server  │  │   (sidebar,  │  │              │
       │              │  │    Enter,    │  │ GET /history │
       │              │  │    hl, chat  │  │ POST /swap   │
       │              │  │    tagging)  │  │ DELETE /N    │
       └──────────────┘  └──────────────┘  └──────────────┘
                               ▲
                               │
                  user clicks #N → swap active diff file →
                  WS diff_request → re-render
```

### Why four hooks (not one or two)

| Hook | Why it has to fire there |
|---|---|
| `PreToolUse` | The whole point of per-query delta is to capture *pre-edit* state. After the Edit, it's gone. |
| `PostToolUse` | We need to know which files are in scope *for this turn* without doing the snapshot work for *every* Bash call. Mark flag = O(1) scope check. |
| `Stop` | Only fires at end of turn — the natural boundary for "what did this query change". Computing diff per-edit would be wasteful and would fight with multi-step edits. |
| `SessionEnd` | Kill our spawned processes so they don't orphan, but **keep history**. The user clears it via UI ✕. |

### Why per-snapshot diff instead of `git diff HEAD --`

The user's request was "*review what just got changed in THIS query*", not "*current state of all touched files vs HEAD*". Those diverge when:

- Files were edited in earlier turns of the same CC session (still in working tree)
- User commits between turns
- `git reset` is run mid-session

Per-snapshot diff is *truly* per-turn: it diffs *the file at the moment PreToolUse fired* against *the file at the moment Stop fired*. Independent of git ref state — that's why archives survive any subsequent `git commit` / `reset` / `amend` / `rebase` / branch switch.

### Why HTTP sidecar (not extend askdiff WS)

askdiff CLI is upstream code and we don't want to fork/maintain it. Its WS protocol is closed (specific message types). Our sidebar needs:
- List archives
- Swap which archive's diff is "active"
- Delete an archive

A separate HTTP service is decoupled and survives upstream upgrades. We bind dual-stack (IPv6 with `IPV6_V6ONLY=0`) to handle Chrome's preference for `::1` on macOS.

### Why inject into `index.html` (not a Chrome extension)

- Zero-install for users — opens with the normal askdiff browser tab
- No extension marketplace gatekeeping
- Per-session JS state is automatic (each session = each CC = each askdiff instance = each tab)
- The patch is idempotent and self-healing: each `askdiff-cc.sh` fire diffs the injected JS against the source file and re-patches if upstream npm-cached the package fresh

### Why patch CSP + Private Network header

askdiff CLI's default CSP is `connect-src ws://localhost:* wss://localhost:*` — fetch to `http://...` is blocked. Chrome 109+ also enforces Private Network Access (PNA) for cross-origin loopback. We:
1. Patch the `connect-src` in `dist/index.js` to add `http://localhost:* http://127.0.0.1:*`
2. Have the sidecar emit `Access-Control-Allow-Private-Network: true`

Both patches are idempotent and reapplied on every fire if the cache rebuilds.

### Key patterns in use

| Pattern | Where | Why |
|---|---|---|
| **Idempotent install / patch** | `install.sh`, `patch_ui()`, `patch_csp()` | Survives reruns and upstream cache rebuilds |
| **Byte-equality re-patch** | `patch_ui()` compares injected JS to source file | Detects out-of-date injection even if marker is present |
| **Suffix-keyed paths** | `/tmp/askdiff-cc-*.${session_id}` | Per-session isolation in shared `/tmp` |
| **Scope filter before flag write** | `mark.sh`, `presnap.sh` | Fast exit for unrelated edits → near-zero overhead on non-scoped turns |
| **Capture pre-edit content for true delta** | `presnap.sh` | Decouples archive from git state |
| **FIFO with metadata index** | `index.json` + `NNNN.diff` files | O(1) add, O(N) list, simple manual inspection |
| **Self-healing UI patch** | `patch_ui()` runs every fire, idempotent | npm cache regen / upstream upgrade auto-recovers |
| **WS hook before React mount** | `<script>` placed at end of `<body>` before deferred ES module | Captures the React-owned WebSocket instance for our own use |
| **CSS Custom Highlight API with `<mark>` fallback** | `setupDblClickHighlight()` | Modern path uses non-DOM-mutating API; legacy path wraps text nodes |
| **Dual-stack IPv6 server** | sidecar `DualStackServer` | macOS Chrome prefers `::1` for `localhost` — must serve both |

### Trade-offs we accepted

- **Bash-mediated file changes are not captured.** PreToolUse hook only fires on Edit / Write / MultiEdit. A `sed -i` or `mv` in a Bash tool call won't be archived. The alternative (post-fire `git status` diff) was rejected because it leaks into "any change" rather than "what THIS turn did".
- **`/tmp` is the storage tier.** Survives normal use, lost on reboot. The cleanup hook explicitly does *not* delete history on SessionEnd — only on user ✕ click. If you want durability across reboot, mv `/tmp/askdiff-cc-history.*` into `~/.local/state/` and adjust the sidecar's `SIDECAR_HISTORY_DIR`.
- **Browser chat is slow on large sessions.** `claude -p --resume <sid>` re-hydrates the entire session jsonl per ask. We didn't implement turn-window truncation because doing it correctly (without breaking context CC needs) is a per-user decision. Asking in your terminal CC is the recommended workflow for substantive discussion.
- **One askdiff instance per CC session.** Port = base + N. If you have 10 parallel CC sessions, ports 7837-7846 are in use. Not a problem for typical workflows.

---

<a name="中文"></a>

## 中文

### 架构概览

```
┌────────────────────────────────────────────────────────────────────┐
│                         Claude Code (TUI)                           │
└─────────────────────────────────┬──────────────────────────────────┘
                                  │ PreToolUse / PostToolUse / Stop /
                                  │ SessionEnd (matcher: Edit|Write|MultiEdit)
                  ┌───────────────┼───────────────────────────┐
                  ▼               ▼                           ▼
        ┌──────────────┐  ┌──────────────┐  ┌──────────────────────┐
        │ presnap.sh   │  │ mark.sh      │  │ fire.sh / cleanup.sh │
        │ (每次 edit)   │  │ (每次 edit)   │  │ (每个 turn)          │
        └──────┬───────┘  └──────┬───────┘  └──────┬───────────────┘
               │                 │                  │
               │ snapshot        │ pending flag     │ 启动 askdiff-cc.sh
               ▼                 ▼                  ▼
        /tmp/askdiff-cc-       /tmp/askdiff-cc-    askdiff-cc.sh
        turnstart.<sid>/       pending.<pid>       (调度器)
               │                                     │
               └─────────── 被消费 ─────────────────┘
                                  │
                                  ▼
                ┌──────────────────────────────────┐
                │ 1. 解析目标 CC session           │
                │ 2. 读它的 jsonl                  │
                │ 3. 按 snapshot diff 算真 delta  │
                │ 4. archive + index.json         │
                │ 5. 端口 N 起 askdiff CLI         │
                │ 6. 端口 N+100 起 HTTP sidecar    │
                │ 7. patch askdiff UI (幂等)      │
                └──────────────┬───────────────────┘
                               │
              ┌────────────────┼──────────────────┐
              ▼                ▼                  ▼
       ┌──────────────┐  ┌──────────────┐  ┌──────────────┐
       │ askdiff CLI  │  │ 浏览器 tab    │  │ Python       │
       │ (Node)       │◄─┤ (自动打开)    ├──┤ sidecar.py   │
       │ port 7837    │  │              │  │ port 7937    │
       │ + CSP patch  │  │ + 注入 JS    │  │ 双栈         │
       │ + WS server  │  │   (sidebar,  │  │              │
       │              │  │    Enter,    │  │ GET /history │
       │              │  │    高亮,     │  │ POST /swap   │
       │              │  │    chat 标签)│  │ DELETE /N    │
       └──────────────┘  └──────────────┘  └──────────────┘
                               ▲
                               │
                  点击 #N → 拷 archive 到 active diff →
                  WS diff_request → 重渲染
```

### 为什么 4 个 hook (不是 1 或 2 个)

| Hook | 为什么必须在这儿 |
|---|---|
| `PreToolUse` | 整个 per-query delta 的关键就是抓**改前**状态. Edit 之后就来不及了. |
| `PostToolUse` | 需要知道本 turn 哪些文件在作用域内, 但又不想给**每个** Bash 调用都做 snapshot. mark flag = O(1) 作用域检查. |
| `Stop` | 只在 turn 末触发 — 是 "本 query 改了啥" 的天然边界. 按 edit 算 diff 又费又跟连续编辑打架. |
| `SessionEnd` | 杀掉我们 spawn 的进程别成孤儿, 但**保留 history**. 用户点 UI ✕ 才清. |

### 为什么用 snapshot diff 而不是 `git diff HEAD --`

用户的需求是 "review **这一轮 query** 改了啥", 不是 "所有动过的文件当前 vs HEAD". 两者在以下情况会分歧:

- 同会话里前几轮已经改过 (working tree 里还有累积)
- 用户在 turn 之间 commit
- 中途跑 `git reset`

按 snapshot diff 才是**真正**的 per-turn: 拿 **PreToolUse 那刻的文件**对比 **Stop 那刻的文件**. 跟 git ref 状态无关 — 所以 archive 对后续 `git commit` / `reset` / `amend` / `rebase` / 切分支全免疫.

### 为什么用 HTTP sidecar (不扩展 askdiff WS)

askdiff CLI 是上游代码, 我们不想 fork 维护. 它 WS 协议是封闭的 (固定消息类型). 我们 sidebar 需要:
- 列 archive
- swap 哪个 archive 的 diff 是 "active"
- 删 archive

独立 HTTP 服务解耦,上游升级不受影响. 我们双栈监听 (IPv6 + `IPV6_V6ONLY=0`) 因为 macOS Chrome 解析 `localhost` 偏好 `::1`.

### 为什么注入 `index.html` (不做 Chrome 插件)

- 用户零安装 — 开原 askdiff 浏览器 tab 即用
- 不走插件商店审查
- 每会话 JS state 天然隔离 (每会话 = 每 CC = 每 askdiff = 每 tab)
- patch 幂等自愈: 每次 `askdiff-cc.sh` fire 都对比已注入 JS 跟源文件,不一致就重打 (npm 缓存重生时也自动恢复)

### 为什么 patch CSP + Private Network header

askdiff CLI 默认 CSP 是 `connect-src ws://localhost:* wss://localhost:*` — 任何 `http://` fetch 都被拦. Chrome 109+ 还强制 Private Network Access (PNA) 跨 origin loopback. 我们:
1. patch `dist/index.js` 里的 `connect-src` 加 `http://localhost:* http://127.0.0.1:*`
2. sidecar 加 `Access-Control-Allow-Private-Network: true` header

两个 patch 都幂等, 每次 fire 都重打(适应 npm 缓存重生).

### 用到的关键设计模式

| 模式 | 用在哪 | 为什么 |
|---|---|---|
| **幂等安装 / patch** | `install.sh`, `patch_ui()`, `patch_csp()` | 重跑无害, 适应上游缓存重生 |
| **字节级 re-patch 判断** | `patch_ui()` 对比注入 JS 跟源文件 | marker 在但内容过期时也能检测 |
| **suffix 键控路径** | `/tmp/askdiff-cc-*.${session_id}` | 共享 `/tmp` 下做 session 级隔离 |
| **写 flag 前做 scope filter** | `mark.sh`, `presnap.sh` | 不相干 edit 秒退 → 非作用域 turn 几乎零开销 |
| **存改前内容算真 delta** | `presnap.sh` | archive 跟 git 解耦的关键 |
| **FIFO + 元数据 index** | `index.json` + `NNNN.diff` | O(1) 加, O(N) 列, 人工 inspect 简单 |
| **UI patch 自愈** | `patch_ui()` 每次 fire 跑, 幂等 | npm 缓存重生 / 上游升级都自动恢复 |
| **WS hook 早于 React mount** | `<script>` 放在 `</body>` 前, 早于 deferred ES module | 抢到 React 自己创建的 WebSocket 实例,自己也能用 |
| **CSS Highlight API + `<mark>` 兜底** | `setupDblClickHighlight()` | 新路径不动 DOM, 老路径包 text node |
| **双栈 IPv6 server** | sidecar `DualStackServer` | macOS Chrome 偏好 `::1`, 必须双栈 |

### 接受的取舍

- **Bash 改的文件抓不到.** PreToolUse 只对 Edit / Write / MultiEdit 触发. Bash 工具里跑 `sed -i` / `mv` 不会进 archive. 替代方案 (fire 后扫 `git status`) 被否决,因为会蔓延到 "任意改动" 而非 "本 turn 改的".
- **`/tmp` 作存储层.** 正常用没问题, 重启会丢. cleanup hook 故意**不删** history (只杀进程), 用户点 ✕ 才清. 想跨重启持久, 把 `/tmp/askdiff-cc-history.*` 挪到 `~/.local/state/` 并调 sidecar 的 `SIDECAR_HISTORY_DIR` 即可.
- **大 session 的浏览器 chat 慢.** `claude -p --resume <sid>` 每次 ask 都 rehydrate 整个 jsonl. 我们没实装 turn-window 截断,因为正确截 (不破坏 CC 需要的上下文) 是因人而异的判断. 复杂讨论建议直接终端 CC 问.
- **每个 CC session 一个 askdiff 实例.** 端口 = base + N. 10 个并行 CC → 占 7837-7846. 一般够用.
