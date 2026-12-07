# agent-kit

新项目初始化时，一次性装好"和 coding agent 协作"的整套流程：规则、验证命令、hooks、skills、CI、自我修正 loop。单人带多个 agent、多人各带 agent 都适用。用 [Copier](https://copier.readthedocs.io/) 生成，模板改进后可以同步到已有项目。

默认**组合 [Trellis](https://github.com/mindfold-ai/Trellis)（固定 0.6.17）**：Trellis 管一个任务怎么做（PRD、设计、实现和检查子 agent、工作日志、跨会话接续），agent-kit 管怎样算合格、怎样不崩（检查命令、hooks、CI 门禁、风险判断、跨任务复盘和清理）。生成时可以选不用 Trellis。

核心思路：**机器能判断的全交给机器判断，每次出错都变成一条新的自动检查。** 人的时间用在方向、取舍和高风险改动上，不逐行审 agent 的代码。来源和论证见 `/workspace/research/agent-collab-workflow-answer-2026-12-06.md`。

## 用法

```sh
uv tool install copier          # 一次性；Trellis 模式还需要 node（npx）和 python3

# 新项目（或已有项目根目录）
copier copy --trust /workspace/agent-kit my-project
cd my-project
git init   # 已有仓库跳过
# Python：uv init --package && uv add --dev pytest
# Node：  npm init -y
scripts/setup
# 写 scripts/smoke、架构文档（Trellis 模式在 .trellis/spec/project/architecture.md，否则 docs/architecture.md），然后：
scripts/doctor --strict && scripts/verify
```

初始化验收清单在生成项目的 `docs/agent-kit.md`。

### 已有项目

```sh
/workspace/agent-kit/adopt <项目目录>            # 默认 Trellis 模式；可加 -d use_trellis=false -d team_mode=true 等
cd <项目目录>
claude "按 .agent-kit/ADOPT.md 完成 agent-kit 接入"   # 或交给任意 agent
scripts/doctor --strict && scripts/verify           # 然后开 PR 让人看一遍
```

`adopt` 要求工作区干净，会新建 `agent-kit-adopt` 分支，先把模板渲染到临时目录逐个比对，再生成：
- 项目自己拥有的文件不覆盖：`.gitignore`（只补条目）、`CLAUDE.md`（开头加一行 `@AGENTS.md`）、PR 模板、CODEOWNERS、架构文档、smoke。
- 原 `AGENTS.md`、`.claude/settings.json` 自动合并：前者并进 `AGENTS.md` 末尾的「原有的项目说明（待整理）」，后者的权限和 hooks 并进新的 settings。
- 其他同名文件（如项目已有的 `scripts/check`）移到 `.agent-kit/legacy/`。agent-kit 的 CI 用单独的 `agent-kit.yml`，不碰项目原有的 workflow。
- 写好接入任务 `.agent-kit/ADOPT.md`（Trellis 模式同时建成 Trellis 任务）：让检查命令对接项目**已经在用**的工具（不强加 ruff、pytest 等）、处理本来就红的基线、写 smoke、根据代码写架构文档、迁移原有规则、处理 legacy 文件。完成标准包括故意改坏代码会被拦下、原有测试和 CI 一个不少。

模板改进后，在项目里：

```sh
copier update -a .agent-kit/copier-answers.yml --trust
```

## 装进项目的东西

| 层 | 文件 | 作用 |
|---|---|---|
| 入口 | `AGENTS.md`，`CLAUDE.md`（`@AGENTS.md`） | 所有 agent 共用的目录，≤100 行 |
| 知识 | `docs/architecture.md`、`docs/code-standards.md`、`docs/decisions/`、`LESSONS.md` | 写进仓库的才算数 |
| 判定 | `scripts/check`、`verify`、`smoke`、`risk`、`doctor` | 本地和 CI 同一个入口 |
| 早反馈 | `.githooks/pre-push`、`.claude/hooks/stop-check.sh` | 坏代码推不上去；Claude Code 在 check 不过时不能结束 |
| 最终判定 | `.github/workflows/agent-kit.yml` | `verify` + `risk`（用基线分支的规则评判 PR） |
| 工作流 | `.agents/skills/`（`.claude/skills` 链接过去） | task-start、verify、ship、decision、retro、gc |
| 自我修正 | `retro`（每天）、`gc`（每周）、`scripts/ralph`、`loops/README.md` | 教训升级成检查；有上限的自动迭代 |
| 多人模式 | `.github/CODEOWNERS`、任务认领、规则所有者 | 只多这三样 |

### Trellis 模式下怎么合在一起

Trellis 的 `init` 遇到已存在的 `AGENTS.md`、`.claude/settings.json` 会直接跳过，所以生成顺序是：先渲染 agent-kit，再 `trellis init`，最后 `scripts/sync-agent-config` 把两边合起来：

- `AGENTS.md`：Trellis 块 + AGENT-KIT 块（来源 `.agent-kit/AGENTS.kit.md`）+ 末尾的项目说明。只替换 AGENT-KIT 块，两边升级互不覆盖。
- `.claude/settings.json`：保留 Trellis 的 hooks，加上 agent-kit 的 Stop hook，以及 `trellis-check` 子 agent 结束时跑 `scripts/check` 的 SubagentStop hook。
- skills：Trellis 的 `.claude/skills` 和 `.agents/skills` 内容不同，不能用符号链接；agent-kit 的 4 个 skill 两处各放一份。
- 去重：不装 `task-start`、`decision`（由 Trellis 的任务、PRD、design.md 代替）；保留 `verify`（走真实用户路径）、`ship`（Trellis 到本地提交为止）、`retro`、`gc`（跨任务，Trellis 没有）。
- 项目知识放在 `.trellis/spec/project/`（architecture、code-standards、verification），这一层 Trellis 不管，`trellis update` 不会覆盖。
- ruff 不检查 Trellis 自带的 Python 脚本；`scripts/risk` 把 `.trellis/tasks`、`workspace` 记为低风险，spec 记为中风险，Trellis 流程文件记为高风险。
- `scripts/doctor` 会检查合并状态。以后 `trellis update` 覆盖掉 agent-kit 的 hook，或有人直接改了 AGENT-KIT 块，doctor 会报错，`scripts/setup` 能修复。

几个值得一提的设计：
- **`scripts/risk`** 按路径和改动内容给 PR 定风险等级。删除或放宽断言、新增 skip、删测试文件都会被识别为"测试被削弱"，CI 里没有 `allow-test-weakening` 标签就拦下。CI 运行的是**基线分支上的** risk 脚本和规则，PR 没法顺手改掉评判它的规则。
- **`scripts/doctor`** 检查这套协作配置本身：AGENTS.md 超长、引用了不存在的文件、skill 缺 frontmatter、CODEOWNERS 没覆盖规则文件、smoke 还没写等。
- **`scripts/ralph`** 是有上限的 Ralph loop：每轮新会话，由 `scripts/verify` 判断完成与否（不信 agent 自己说完成）。连续两轮没有提交、或连续两轮同样的失败，就提前停止。

## 自测

```sh
tests/selftest.sh
```

用模板生成真实项目（示例 todo CLI），验证 83 项：生成和初始化检查、故意改坏代码被 smoke 拦下（单元测试仍然是绿的）、风险判断和测试削弱识别、Stop hook、doctor 的各种损坏检测、ralph 的停止条件、pre-push 拦截、单人/多人/Node 模式生成、copier update 保留项目自己的改动；Trellis 模式下的合并结果、被覆盖后的检测和修复、SubagentStop hook、风险分级、升级 agent-kit 后 Trellis 块和项目说明都保留；已有项目接入时各类冲突文件的处理；doctor 发现偶发失败的 `| grep -q` 写法。

另外做过真实 agent 试用（2026-12-07，未写进自测）：
- **Claude Code + Trellis 模式**：headless、无人值守完成"加 done 命令"。它建了 Trellis 任务，写了 `prd.md` 和 `design.md`，派 `trellis-implement` 实现、`trellis-check` 检查（跑了 `scripts/check`，并故意改坏代码确认测试会失败），用 `trellis-update-spec` 补了 spec，提交前后都跑了 `scripts/verify`，然后跑了 `scripts/risk`，最后归档任务、写工作日志。另一次运行确认了 SubagentStop（trellis-check）和 Stop hook 都会触发（`.git/agent-kit-hooks.log` 有记录）。
- **已有项目接入**：在 agent-memory-hub 的副本上（另外加了一份 CLAUDE.md、settings.json 和 ci.yml，模拟已有配置）跑 `adopt`，再让 Claude Code 无人值守地完成接入任务。它沿用了项目原有的 `unittest`，没有引入 ruff、pytest，还把"只用标准库"这条规则写成了检查脚本；smoke 起真实服务，走"采集 → 查询 → 脱敏 → trace"并测了 403；故意关掉脱敏，测试和 smoke 都拦下了。项目原有测试和 CI 没动。复跑时发现它写的 smoke 有偶发失败（pipefail 下 `curl | grep -q`），于是把这类写法加进了 doctor 和硬规则；对这个项目 `copier update` 后，doctor 也指出了那一行。
- **Codex + Trellis 模式**：能按顺序说出组合后的流程和完成定义，并分清哪些 skill 来自 Trellis、哪些来自 agent-kit。
- **Claude Code**：headless 完成"加 done 命令"。它读了 AGENTS.md 和 skills，写了决策记录，补了测试和 smoke，故意改坏代码证明检查有效，只报告了实际跑过的命令。Stop hook 也正常触发。
- **Codex**：从 `.agents/skills/` 发现了全部 6 个 skill，能正确说出完成的定义和该跑的命令。

## 已知限制

- Trellis 模式下，Trellis 的提交步骤会自动生成归档和日志提交，这两个提交不带项目的提交约定；Trellis 默认会在开任务、开工、提交前等人确认，交互使用时保留，无人值守时用提示里的「无人值守」跳过。
- Codex 的 Trellis hooks 要在 `~/.codex/config.toml` 打开 `features.hooks` 并 `/hooks` 批准一次，否则只能靠 Codex 自己读文件（会降级但能用）。
- Stop hook 只给 Claude Code 配了。Codex 等其他 agent 靠 pre-push hook 和 CI 兜底；Codex 的 hooks 格式还没验证。
- DeepSeek Harness、Droid 没有实测，它们读 AGENTS.md，应能用，未确认。
- 分支保护、合并队列、CODEOWNERS 强制审批，需要在 GitHub 仓库设置里手动打开（清单在 `docs/agent-kit.md`）。
- `scripts/risk` 是启发式判断：断言计数靠正则，不同测试框架可能漏判或误判。它的作用是把可疑改动标出来交给人确认，不能替代人的判断。
- 内置的栈只有 Python（uv + ruff + pytest）和 Node（npm）；其他栈选"其他"，自己填命令。
- 每日 retro、每周 gc 的定时触发需要自己配（`loops/README.md` 给了 `/loop`、cron、`claude -p`、`codex exec` 的写法），没有自动安装。
