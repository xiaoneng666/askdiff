# Installation

[English](#english) · [中文](#中文)

---

<a name="english"></a>

## English

### Prerequisites

| Tool | Why | Minimum |
|---|---|---|
| `jq` | Parse JSON from hook stdin + edit `settings.json` | any recent |
| `python3` | The HTTP sidecar (stdlib only, no pip needed) | 3.7+ |
| `node` / `npx` | Underlying askdiff CLI runs on Node | 18+ |
| `git` | Used by `askdiff-cc.sh` to compute diffs | any |
| Claude Code | The whole thing exists to enhance it | 2.x |

macOS:
```bash
brew install jq        # python3 / node ship with most setups, otherwise:
brew install python3 node
```

Linux:
```bash
sudo apt install jq python3 nodejs git   # Debian/Ubuntu
sudo dnf install jq python3 nodejs git   # Fedora
```

### Install

```bash
./install.sh
```

What the installer does:
1. Verifies all five tools above are on `PATH`
2. Copies `bin/` → `~/.claude/bin/`, `hooks/` → `~/.claude/hooks/`, `skills/` → `~/.claude/skills/`
3. Makes shell scripts executable
4. Backs up your existing `~/.claude/settings.json` (timestamped backup), then *idempotently* registers four hook entries
5. Prints next steps

The installer is **idempotent**: re-running it overwrites scripts with the latest version and removes any duplicate hook registrations from `settings.json`.

### Restart Claude Code

Hooks are loaded **once at CC process start**. You must exit and relaunch Claude Code after install for the new hooks to activate.

### Customization

#### Scope

Default scope = `cwd` of the invoking CC session (read from `~/.claude/sessions/<pid>.json`).

Override via env var (colon-separated for multiple paths):
```bash
export ASKDIFF_CC_SCOPE=/Users/me/work/projA:/Users/me/work/projB
```

Add this to your `~/.zshrc` / `~/.bashrc` to persist across CC restarts.

#### Sidebar look & feel

Set in `~/.claude/bin/askdiff-cc-injected.js`:
- `SIDEBAR_W_DEFAULT` — initial width when expanded (default 380px)
- `SIDEBAR_W_MIN` / `SIDEBAR_W_MAX` — drag-resize bounds
- `COLLAPSED_W` — thin-tab width (default 40px)

Re-injection happens automatically the next time `askdiff-cc.sh` fires (it diff-checks the injected JS against the source file and re-patches if they differ).

#### History retention

`askdiff-cc.sh` keeps the **last 50** archives per session (FIFO eviction). Change the constant in the script:
```bash
# in askdiff-cc.sh, around line ~265:
if [ "$total" -ge 50 ]; then    # ← bump this
```

### Verify

```bash
# Hooks registered?
jq '.hooks | keys' ~/.claude/settings.json
# Should show: ["PostToolUse","PreToolUse","SessionEnd","Stop"] (among others)

# Scripts in place?
ls ~/.claude/bin/askdiff-cc* ~/.claude/hooks/askdiff-cc-*

# After making an edit in a CC session, archive should appear:
ls /tmp/askdiff-cc-history.<your-session-id>/
```

### Uninstall

```bash
# Restore the most recent settings.json backup
ls -t ~/.claude/settings.json.bak-askdiff-cc-* | head -1 | xargs -I{} cp {} ~/.claude/settings.json

# Remove the scripts
rm -rf ~/.claude/bin/askdiff-cc* \
       ~/.claude/hooks/askdiff-cc-* \
       ~/.claude/skills/askdiff-cc

# Clean /tmp state (optional — survives reboot anyway)
rm -rf /tmp/askdiff-cc-*
```

### Troubleshooting

**The sidebar shows `sidecar unreachable: ...`**
The Python sidecar didn't start. Check `/tmp/askdiff-cc-sidecar.<sid>.log`.
Common causes: port 7937 + N already in use, or python3 not on `PATH` for the hook context.

**Browser console shows CSP violation**
The CSP patch on the askdiff bundle didn't apply (or was reverted by an upgrade). Re-run `~/.claude/bin/askdiff-cc.sh` once — it re-applies the patch automatically.

**Hooks don't seem to fire**
Did you restart Claude Code after install? Settings are not hot-reloaded.

**Variable highlight doesn't show**
Open DevTools console — should see either `using CSS Custom Highlight API` or `using <mark> fallback for highlight`. If neither, check that JS is being injected (`grep askdiff-cc-ui-patch ~/.npm/_npx/*/node_modules/askdiff/dist/ui/index.html`).

---

<a name="中文"></a>

## 中文

### 前置依赖

| 工具 | 用途 | 最低版本 |
|---|---|---|
| `jq` | hook 解析 JSON + 编辑 `settings.json` | 任意近期版 |
| `python3` | HTTP sidecar (只用标准库, 不需 pip) | 3.7+ |
| `node` / `npx` | 底层 askdiff CLI 是 Node | 18+ |
| `git` | `askdiff-cc.sh` 用它算 diff | 任意 |
| Claude Code | 这玩意儿就是为了增强它 | 2.x |

macOS:
```bash
brew install jq                                      # python3/node 多数系统已有
brew install python3 node                            # 若没有
```

Linux:
```bash
sudo apt install jq python3 nodejs git              # Debian/Ubuntu
sudo dnf install jq python3 nodejs git              # Fedora
```

### 安装

```bash
./install.sh
```

安装器做的事:
1. 验证 5 个工具都在 `PATH`
2. `bin/` → `~/.claude/bin/`, `hooks/` → `~/.claude/hooks/`, `skills/` → `~/.claude/skills/`
3. 给 shell 脚本加 `+x`
4. 备份现有 `~/.claude/settings.json` (带时间戳), 然后**幂等地**注册 4 个 hook 条目
5. 打印下一步

安装器是**幂等的**: 重复跑会用最新脚本覆盖旧的, 并删除 `settings.json` 里重复的 hook 注册。

### 重启 Claude Code

Hooks 在 **CC 进程启动那一刻**加载, 不会热重载。装完必须**退出再重开** CC, 新 hooks 才生效。

### 自定义

#### 作用域

默认 = 调用方 CC session 的 `cwd` (从 `~/.claude/sessions/<pid>.json` 读)。

环境变量覆盖 (冒号分多个路径):
```bash
export ASKDIFF_CC_SCOPE=/Users/me/work/projA:/Users/me/work/projB
```

写进 `~/.zshrc` / `~/.bashrc` 让它跨 CC 重启持久化。

#### Sidebar 样式

调 `~/.claude/bin/askdiff-cc-injected.js`:
- `SIDEBAR_W_DEFAULT` — 展开时初始宽 (默认 380px)
- `SIDEBAR_W_MIN` / `SIDEBAR_W_MAX` — 拖动调宽的边界
- `COLLAPSED_W` — 折叠细条宽 (默认 40px)

下次 `askdiff-cc.sh` fire 时会自动重新注入 (它会对比注入过的 JS 跟源文件,不一致就重打)。

#### History 上限

`askdiff-cc.sh` 给每个 session 保留**最近 50 条** archive (FIFO 淘汰)。改这个常量:
```bash
# askdiff-cc.sh 约 265 行附近:
if [ "$total" -ge 50 ]; then    # ← 这里改
```

### 验证

```bash
# Hooks 注册了吗?
jq '.hooks | keys' ~/.claude/settings.json
# 应该有 ["PostToolUse","PreToolUse","SessionEnd","Stop"] 几个 key

# 脚本到位了吗?
ls ~/.claude/bin/askdiff-cc* ~/.claude/hooks/askdiff-cc-*

# CC 改一次代码后, archive 应该出现:
ls /tmp/askdiff-cc-history.<你的-session-id>/
```

### 卸载

```bash
# 恢复最近一次 settings.json 备份
ls -t ~/.claude/settings.json.bak-askdiff-cc-* | head -1 | xargs -I{} cp {} ~/.claude/settings.json

# 删脚本
rm -rf ~/.claude/bin/askdiff-cc* \
       ~/.claude/hooks/askdiff-cc-* \
       ~/.claude/skills/askdiff-cc

# 清 /tmp 状态 (可选, 重启也会清)
rm -rf /tmp/askdiff-cc-*
```

### 排障

**侧栏显示 `sidecar unreachable: ...`**
Python sidecar 没起。看 `/tmp/askdiff-cc-sidecar.<sid>.log`。常见原因: 7937+N 端口被占, 或者 python3 不在 hook 上下文的 `PATH` 里。

**浏览器 console 报 CSP violation**
askdiff bundle 的 CSP patch 没应用 (或者被 npm 升级覆盖了)。手动跑一次 `~/.claude/bin/askdiff-cc.sh` 即可,它会自动重打 patch。

**Hooks 不触发**
装完重启 CC 了吗? 配置不热重载。

**双击变量没高亮**
打开 DevTools console — 应该看到 `using CSS Custom Highlight API` 或 `using <mark> fallback for highlight`. 一个都没有, 检查 JS 是不是没注入 (`grep askdiff-cc-ui-patch ~/.npm/_npx/*/node_modules/askdiff/dist/ui/index.html`).
