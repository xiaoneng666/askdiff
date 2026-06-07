# Contributing to askdiff-cc

[English](#english) · [中文](#中文)

---

<a name="english"></a>

## English

This branch is a standalone derivative of
[`narghev/askdiff`](https://github.com/narghev/askdiff). Contributions
here only target the askdiff-cc files (this branch's root); for upstream
askdiff itself, follow the [upstream CONTRIBUTING.md](https://github.com/narghev/askdiff/blob/main/CONTRIBUTING.md).

### Report a bug

Open an issue on this fork (or the upstream repo if no fork issue
tracker is available) with title prefix `[askdiff-cc]`. Include:

- macOS / Linux version
- Output of `bash --version`, `python3 --version`, `node --version`, `jq --version`
- Claude Code version (top of any CC session shows it)
- Contents of `/tmp/askdiff-cc-sidecar.<sid>.log` and `/tmp/askdiff-cc.<sid>.log` for the affected session
- DevTools Console output if the issue is visual

### Submit a change

1. Fork this branch (`askdiff-cc`) on GitHub
2. Clone with `-b askdiff-cc` to land directly on this branch
3. Create a feature branch off it, e.g. `feat/your-change`
4. Edit files at the root level only
5. Run sanity checks:
   - `bash -n bin/*.sh`
   - `bash -n hooks/*.sh`
   - `python3 -c "import ast; ast.parse(open('bin/askdiff-cc-sidecar.py').read())"`
   - `node --check bin/askdiff-cc-injected.js`
6. Test the installer in an isolated `CLAUDE_CONFIG_DIR`:
   `CLAUDE_CONFIG_DIR=/tmp/cc-test-$(date +%s) bash install.sh`
7. Commit with subject `feat(askdiff-cc): your change`
8. Push and open a PR against the `askdiff-cc` branch on the fork

### Coding conventions

- **Shell scripts**: POSIX-compatible `bash` for hooks (CC's hook runner
  may not be zsh). `bin/askdiff-cc.sh` may use zsh (`#!/usr/bin/env zsh`
  is explicit there because it uses zsh array syntax for argv).
- **Python sidecar**: standard library only, no third-party deps.
  Python 3.7+.
- **Injected JS**: vanilla ES2015+, no bundler. Defensive against
  React re-rendering. CSS Custom Highlight API where supported, falls
  back to `<mark>` wrap.
- Every patch / install step must be **idempotent**. Re-running must
  not break state.
- Side effects (files, hooks, processes) must isolate by session ID —
  never by username or hardcoded path.

### Don't

- Don't add network calls beyond `localhost`.
- Don't introduce required dependencies (no `pip install`, no extra
  `npm install`; npx for upstream askdiff is already load-bearing).
- Don't add company-specific or environment-specific paths. The scope
  is read from the CC session manifest by default; override via the
  `ASKDIFF_CC_SCOPE` env var.

### License

By contributing, you agree your changes are released under the MIT
license (see [LICENSE](LICENSE)).

---

<a name="中文"></a>

## 中文

这个分支是 [`narghev/askdiff`](https://github.com/narghev/askdiff) 的独立衍生.
这里的贡献只针对 askdiff-cc 文件 (本分支根目录); 上游 askdiff 自身的贡献请遵循
[上游 CONTRIBUTING.md](https://github.com/narghev/askdiff/blob/main/CONTRIBUTING.md).

### 报 bug

去这个 fork 提 issue (没 issue tracker 就去上游). 标题前缀 `[askdiff-cc]`. 附上:

- macOS / Linux 版本
- `bash --version`, `python3 --version`, `node --version`, `jq --version`
- Claude Code 版本 (任意 CC 会话顶部能看到)
- 该会话的 `/tmp/askdiff-cc-sidecar.<sid>.log` 和 `/tmp/askdiff-cc.<sid>.log`
- UI 问题附 DevTools Console 输出

### 提交改动

1. 在 GitHub 上 fork 这个 `askdiff-cc` 分支
2. clone 时加 `-b askdiff-cc` 直接落到本分支
3. 基于它切个 feature 分支, 如 `feat/your-change`
4. 改根目录下文件
5. 跑基础语法自查:
   - `bash -n bin/*.sh`
   - `bash -n hooks/*.sh`
   - `python3 -c "import ast; ast.parse(open('bin/askdiff-cc-sidecar.py').read())"`
   - `node --check bin/askdiff-cc-injected.js`
6. 在隔离的 `CLAUDE_CONFIG_DIR` 下测安装器:
   `CLAUDE_CONFIG_DIR=/tmp/cc-test-$(date +%s) bash install.sh`
7. commit 用 `feat(askdiff-cc): your change`
8. push 后对 fork 的 `askdiff-cc` 分支开 PR

### 编码规范

- **Shell 脚本**: hook 用 POSIX 兼容的 `bash` (CC 的 hook runner 不保证是 zsh).
  `bin/askdiff-cc.sh` 可以用 zsh (显式 `#!/usr/bin/env zsh`, 因为脚本用到了
  zsh array 语法处理 argv).
- **Python sidecar**: 只用标准库, 不引第三方依赖. Python 3.7+.
- **注入的 JS**: 原生 ES2015+, 不用 bundler. 防 React 重渲染. CSS 高亮优先用
  Custom Highlight API, 不支持时 fallback `<mark>` 包裹.
- 每个 patch / install 步骤必须**幂等**. 重跑不能破坏现有状态.
- 副作用 (文件 / hook / 进程) 必须按 session ID 隔离 — 绝不用用户名或硬编码路径.

### 别做这些事

- 别加 `localhost` 之外的网络调用.
- 别引入必需的依赖 (不要 `pip install`, 不要额外的 `npm install`; 上游 askdiff
  的 npx 已经是承重依赖了).
- 别在脚本里加公司特定 / 环境特定的路径. 作用域默认从 CC session manifest 读,
  通过 `ASKDIFF_CC_SCOPE` 环境变量覆盖.

### 许可证

提交 PR 即视为你同意以 MIT 许可证 (见 [LICENSE](LICENSE)) 发布你的改动.
