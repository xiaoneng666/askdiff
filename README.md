# askdiff-cc

> **Per-query, commit-resilient code-review history for Claude Code, in your browser.**
>
> A derivative work of [`narghev/askdiff`](https://github.com/narghev/askdiff) —
> built **on top of** the original askdiff browser diff viewer, automating
> when it opens, scoping it to a single Claude Code (CC) turn at a time, and
> archiving every turn's changes into a persistent timeline that survives
> `git commit` / `reset`.

[English](#english) · [中文](#中文)

---

<a name="english"></a>

## English

### What this branch is

This branch is **not** a contribution back to upstream `narghev/askdiff`.
It is a **standalone derivative tool** that lives in a fork of that
repo, because askdiff-cc is built *on top of* the upstream askdiff CLI
and reuses its browser UI. The two share no code at the source level —
askdiff-cc orchestrates askdiff at runtime via Claude Code hooks and
patches the askdiff CLI's bundled UI bytes on disk.

So what you see in this branch is **only** the askdiff-cc files:

```
README.md              ← this file
USAGE.md               ← scenario tutorials (bilingual)
INSTALL.md             ← setup + troubleshooting (bilingual)
DESIGN.md              ← architecture + design patterns (bilingual)
CONTRIBUTING.md        ← contribution rules
LICENSE                ← MIT
install.sh             ← one-shot installer
bin/
  askdiff-cc.sh           main orchestrator (zsh)
  askdiff-cc-sidecar.py   HTTP API for the sidebar (Python stdlib)
  askdiff-cc-injected.js  vanilla-JS UI injection
hooks/
  askdiff-cc-presnap.sh   PreToolUse  → pre-edit file snapshot
  askdiff-cc-mark.sh      PostToolUse → scope check + pending flag
  askdiff-cc-fire.sh      Stop         → trigger orchestrator
  askdiff-cc-cleanup.sh   SessionEnd   → kill processes (history persists)
skills/askdiff-cc/SKILL.md   manual /askdiff-cc command for Claude Code
```

For the **original askdiff source** (TypeScript packages, CLI, server,
UI), check out the upstream `main` branch.

### What's based on askdiff (what we reuse)

| Component | How we use it |
|---|---|
| The askdiff CLI npm package | We `spawn` it like a regular library — runs the WebSocket server, serves the prebuilt UI bundle, handles chat asks |
| The askdiff browser UI | We **patch its `index.html`** on disk to inject our sidebar JS, then it runs in the same browser tab |
| The askdiff WebSocket protocol | We hook `window.WebSocket` to capture the React-owned instance, then send `diff_request` messages to make the server re-read the active diff file |
| The `--resume <sessionId>` mechanism in askdiff for chat | Untouched — chat questions still route to the same CC session via the same path |

### What's added on top of askdiff

| Capability | Original `/askdiff` | `askdiff-cc` |
|---|---|---|
| **When the diff UI opens** | Manual: you type `/askdiff` | Automatic: every CC turn that touched files in scope |
| **What the diff shows** | `git diff <description>` — current single-repo state | Per-turn snapshot delta, decoupled from git refs |
| **Multi-repo parent cwd** | Errors (parent is not a git repo) | Walks each touched file to its `.git`, unions per-repo diffs with path-prefix rewriting |
| **History across turns** | Whatever the current `git diff` reports | Archive of every prior turn's delta, labeled with your original query text |
| **After you `git commit`** | The diff disappears — you can no longer see what you asked CC for yesterday | All archives still there — independent of git state |
| **Multiple parallel CC sessions** | Single askdiff instance, single port | Per-session askdiff CLI + sidecar pair, isolated history per session UUID |
| **Browser sidebar** | None | IDEA-style right-side tool window: collapsible, drag-resizable, search/filter, persistent state via localStorage |
| **Variable highlight** | None | Double-click → whole-word identifier highlight via CSS Custom Highlight API (with `<mark>` fallback) |
| **Chat input** | Click Send button | Enter sends (Shift+Enter newlines, IME-safe for Chinese / Japanese / Korean input methods) |
| **Chat header tags** | None | Each chat message header is auto-tagged with the archive (`#3`) or `Latest` view that was active when you asked |
| **CSP for our sidebar** | Default `connect-src` only allows `ws://localhost:*` | We patch the CSP in `dist/index.js` to also allow `http://localhost:* http://127.0.0.1:*` |
| **Private Network Access** | Not handled | Sidecar sends `Access-Control-Allow-Private-Network: true` for Chrome 109+ loopback cross-origin |
| **Process lifecycle** | One CLI per `/askdiff` invocation, no auto-cleanup | Hooks own the lifecycle — `SessionEnd` kills the CLI + sidecar; archives stay on disk |

### Why this is a derivative (not a fork PR)

- **Scope**: askdiff is a focused tool. askdiff-cc adds 2500+ lines of
  shell / Python / JS that pull in opinions about how Claude Code
  workflows should look. That doesn't fit upstream.
- **Stack**: askdiff is TypeScript / pnpm / Node. askdiff-cc is bash /
  Python stdlib / vanilla JS. Different ecosystem.
- **Coupling**: askdiff-cc is intentionally a runtime overlay. It
  doesn't touch askdiff's source code; it patches the npm-cached
  bundles in place at install time and re-applies on every fire. This
  means upstream can ship new releases freely.

### Quick start

```bash
# Prerequisites: jq, python3, node 18+, git
./install.sh

# Restart Claude Code so it loads the new hooks
# Then ask CC to edit anything under your session cwd
# A browser tab will auto-open with the diff at the end of the turn
```

See **[INSTALL.md](INSTALL.md)** for prerequisites, customization,
and troubleshooting.

### Detailed usage

See **[USAGE.md](USAGE.md)** for scenarios: single-session workflow,
post-commit review, cross-subrepo diff, multi-session isolation,
search & filter, variable highlight, in-browser chat.

### Design

See **[DESIGN.md](DESIGN.md)** for the full architecture, the four-hook
pipeline, the patterns in use (idempotent install / patch, byte-equality
re-patching, suffix-keyed paths, scope filter before flag write,
self-healing UI injection, etc.), and the trade-offs accepted.

### Contributing

See **[CONTRIBUTING.md](CONTRIBUTING.md)** for bug reports and PRs.
Only files in this branch (root level) are in scope — upstream
askdiff source is out of scope for this branch.

### License

MIT — see [LICENSE](LICENSE).

### Acknowledgements

- [`narghev/askdiff`](https://github.com/narghev/askdiff) — the
  underlying diff viewer + WebSocket server + browser UI that
  askdiff-cc orchestrates.
- Anthropic Claude Code — the host environment for the hooks.

---

<a name="中文"></a>

## 中文

### 这个分支是什么

这个分支**不是**给上游 `narghev/askdiff` 提的 PR. 它是一个**独立的衍生工具**,
寄居在 askdiff fork 里, 因为 askdiff-cc 是**基于** 上游 askdiff CLI 改造的,
复用它的浏览器 UI. 两者源码层无任何耦合 — askdiff-cc 在运行时通过
Claude Code hooks 编排 askdiff, 并在磁盘上 patch askdiff CLI 打包后的 UI 字节.

所以这个分支里**只有** askdiff-cc 自己的文件:

```
README.md              ← 本文件
USAGE.md               ← 场景化教程 (双语)
INSTALL.md             ← 安装 + 排障 (双语)
DESIGN.md              ← 架构 + 设计模式 (双语)
CONTRIBUTING.md        ← 贡献规则
LICENSE                ← MIT
install.sh             ← 一键安装
bin/
  askdiff-cc.sh           主调度 (zsh)
  askdiff-cc-sidecar.py   sidebar 用的 HTTP API (Python 标准库)
  askdiff-cc-injected.js  原生 JS UI 注入
hooks/
  askdiff-cc-presnap.sh   PreToolUse  → 改前文件快照
  askdiff-cc-mark.sh      PostToolUse → 作用域检查 + 写 pending flag
  askdiff-cc-fire.sh      Stop         → 触发主调度
  askdiff-cc-cleanup.sh   SessionEnd   → 杀进程 (history 保留)
skills/askdiff-cc/SKILL.md   Claude Code 里手动 /askdiff-cc 命令
```

要看 **askdiff 原始源码** (TypeScript packages / CLI / server / UI), 切到上游 `main` 分支看.

### 基于 askdiff 的部分 (我们复用了什么)

| 组件 | 怎么用 |
|---|---|
| askdiff CLI npm 包 | 当库 `spawn` — 它负责跑 WebSocket server / serve 预编译 UI / 处理 chat ask |
| askdiff 浏览器 UI | **在磁盘上 patch 它的 `index.html`** 注入我们的 sidebar JS, 之后跑在同一个浏览器 tab |
| askdiff WebSocket 协议 | hook `window.WebSocket` 抓 React 创建的实例, 然后发 `diff_request` 让 server 重读 active diff 文件 |
| askdiff chat 用的 `--resume <sessionId>` 机制 | 没动 — chat 问题仍按原路径路由到同一个 CC 会话 |

### 改造了什么 (askdiff-cc 加了什么)

| 能力 | 原版 `/askdiff` | `askdiff-cc` |
|---|---|---|
| **diff UI 何时打开** | 手动: 你打 `/askdiff` | 自动: 每个 CC turn 只要碰了作用域内文件 |
| **diff 显示什么** | `git diff <描述>` — 当前单仓状态 | 按 turn snapshot 算 delta, 跟 git ref 解耦 |
| **多仓父目录 cwd** | 报错 (父目录不是 git 仓) | 给每个动过的文件向上找 `.git`, 跨子仓 union, 路径加前缀重写 |
| **跨 turn 历史** | 只能看当前 `git diff` | archive 每一轮的 delta, 用你的原话当 label |
| **`git commit` 之后** | diff 没了 — 看不到昨天让 CC 干了啥 | archive 仍在 — 跟 git 状态解耦 |
| **多 CC 会话并行** | 一个 askdiff 实例, 一个端口 | 每会话一对 askdiff CLI + sidecar, 按 session UUID 隔离 history |
| **浏览器侧栏** | 无 | IDEA 风右侧工具窗: 可折叠 / 可拖宽 / 搜索过滤 / `localStorage` 状态记忆 |
| **变量高亮** | 无 | 双击 → 整词 identifier 匹配高亮, 用 CSS Custom Highlight API (兜底 `<mark>` 包裹) |
| **chat 输入框** | 点 Send 按钮 | Enter 发送 (Shift+Enter 换行, 中日韩 IME 选词安全) |
| **chat 消息头标签** | 无 | 每条 chat 头自动加上"提问时正在看哪个 archive" 的徽章 (`#3` 或 `Latest`) |
| **sidebar 用的 CSP** | 默认 `connect-src` 只允许 `ws://localhost:*` | 我们 patch `dist/index.js` 的 CSP, 加上 `http://localhost:* http://127.0.0.1:*` |
| **Private Network Access** | 没处理 | sidecar 发 `Access-Control-Allow-Private-Network: true`, 适配 Chrome 109+ loopback 跨源策略 |
| **进程生命周期** | 一个 `/askdiff` invocation 一个 CLI, 无自动清理 | hook 接管生命周期 — `SessionEnd` 杀 CLI + sidecar; archive 留在磁盘 |

### 为啥做成衍生 (而不是给上游 PR)

- **scope 不一样**: askdiff 是个聚焦工具. askdiff-cc 加了 2500+ 行 shell /
  Python / JS, 里面有关于 "Claude Code 工作流应该长啥样" 的设计观点. 这不该塞到上游.
- **技术栈不一样**: askdiff 是 TypeScript / pnpm / Node. askdiff-cc 是 bash /
  Python 标准库 / 原生 JS. 不同生态.
- **耦合方式**: askdiff-cc 故意做成运行时叠加层. 不改 askdiff 源码; 安装时给
  npm 缓存的 bundle 打 patch, 每次 fire 时重打. 这样上游可以自由发新版.

### 快速上手

```bash
# 前置: jq, python3, node 18+, git
./install.sh

# 重启 Claude Code 让它加载新 hooks
# 然后让 CC 改 session cwd 下任意文件
# 本轮结束浏览器自动打开 diff
```

详细见 **[INSTALL.md](INSTALL.md)**.

### 详细用法

见 **[USAGE.md](USAGE.md)**: 单会话工作流 / commit 后回看 / 跨子仓 diff /
多会话隔离 / 搜索过滤 / 变量高亮 / 浏览器内 chat.

### 设计

见 **[DESIGN.md](DESIGN.md)** — 完整架构 / 4-hook 流水线 / 用到的模式
(幂等安装 / 字节级 re-patch / suffix 键控路径 / 写 flag 前作用域过滤 /
自愈 UI 注入) / 接受的取舍.

### 贡献

见 **[CONTRIBUTING.md](CONTRIBUTING.md)** — bug 反馈和 PR 规则. 只针对
本分支根目录下的文件; 上游 askdiff 源码不在本分支 scope 内.

### 许可证

MIT — 见 [LICENSE](LICENSE).

### 致谢

- [`narghev/askdiff`](https://github.com/narghev/askdiff) — 底层
  diff viewer + WebSocket server + 浏览器 UI, askdiff-cc 在它之上做编排.
- Anthropic Claude Code — hooks 的宿主环境.
