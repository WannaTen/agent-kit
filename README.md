# agent-kit

新项目初始化时，一次性装好"和 coding agent 协作"的整套流程：规则、验证命令、hooks、skills、CI、自我修正 loop。单人带多个 agent、多人各带 agent 都适用。用 [Copier](https://copier.readthedocs.io/) 生成，模板改进后可以同步到已有项目。

核心思路：**机器能判断的全交给机器判断，每次出错都变成一条新的自动检查。** 人的时间用在方向、取舍和高风险改动上，不逐行审 agent 的代码。来源和论证见 `/workspace/research/agent-collab-workflow-answer-2026-12-06.md`。

## 用法

```sh
uv tool install copier          # 一次性

# 新项目（或已有项目根目录）
copier copy --trust /workspace/agent-kit my-project
cd my-project
git init   # 已有仓库跳过
# Python：uv init --package && uv add --dev pytest
# Node：  npm init -y
scripts/setup
# 写 scripts/smoke、docs/architecture.md，然后：
scripts/doctor --strict && scripts/verify
```

初始化验收清单在生成项目的 `docs/agent-kit.md`。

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
| 最终判定 | `.github/workflows/ci.yml` | `verify` + `risk`（用基线分支的规则评判 PR） |
| 工作流 | `.agents/skills/`（`.claude/skills` 链接过去） | task-start、verify、ship、decision、retro、gc |
| 自我修正 | `retro`（每天）、`gc`（每周）、`scripts/ralph`、`loops/README.md` | 教训升级成检查；有上限的自动迭代 |
| 多人模式 | `.github/CODEOWNERS`、任务认领、规则所有者 | 只多这三样 |

几个值得一提的设计：
- **`scripts/risk`** 按路径和改动内容给 PR 定风险等级。删除或放宽断言、新增 skip、删测试文件都会被识别为"测试被削弱"，CI 里没有 `allow-test-weakening` 标签就拦下。CI 运行的是**基线分支上的** risk 脚本和规则，PR 没法顺手改掉评判它的规则。
- **`scripts/doctor`** 检查这套协作配置本身：AGENTS.md 超长、引用了不存在的文件、skill 缺 frontmatter、CODEOWNERS 没覆盖规则文件、smoke 还没写等。
- **`scripts/ralph`** 是有上限的 Ralph loop：每轮新会话，由 `scripts/verify` 判断完成与否（不信 agent 自己说完成）。连续两轮没有提交、或连续两轮同样的失败，就提前停止。

## 自测

```sh
tests/selftest.sh
```

用模板生成真实项目（示例 todo CLI），验证 44 项：生成和初始化检查、故意改坏代码被 smoke 拦下（单元测试仍然是绿的）、风险判断和测试削弱识别、Stop hook、doctor 的各种损坏检测、ralph 的停止条件、pre-push 拦截、单人/多人/Node 模式生成、copier update 保留项目自己的改动。

另外做过一次真实 agent 试用（2026-12-07，未写进自测）：
- **Claude Code**：headless 完成"加 done 命令"。它读了 AGENTS.md 和 skills，写了决策记录，补了测试和 smoke，故意改坏代码证明检查有效，只报告了实际跑过的命令。Stop hook 也正常触发。
- **Codex**：从 `.agents/skills/` 发现了全部 6 个 skill，能正确说出完成的定义和该跑的命令。

## 已知限制

- Stop hook 只给 Claude Code 配了。Codex 等其他 agent 靠 pre-push hook 和 CI 兜底；Codex 的 hooks 格式还没验证。
- DeepSeek Harness、Droid 没有实测，它们读 AGENTS.md，应能用，未确认。
- 分支保护、合并队列、CODEOWNERS 强制审批，需要在 GitHub 仓库设置里手动打开（清单在 `docs/agent-kit.md`）。
- `scripts/risk` 是启发式判断：断言计数靠正则，不同测试框架可能漏判或误判。它的作用是把可疑改动标出来交给人确认，不能替代人的判断。
- 内置的栈只有 Python（uv + ruff + pytest）和 Node（npm）；其他栈选"其他"，自己填命令。
- 每日 retro、每周 gc 的定时触发需要自己配（`loops/README.md` 给了 `/loop`、cron、`claude -p`、`codex exec` 的写法），没有自动安装。
