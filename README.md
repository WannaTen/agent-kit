# agent-kit

新项目初始化时，一次性装好"和 coding agent 协作"的整套流程：规则、验证命令、hooks、skills、CI、自我修正 loop。单人带多个 agent、多人各带 agent 都适用。用 [Copier](https://copier.readthedocs.io/) 生成，模板改进后可以同步到已有项目。

默认只装 agent-kit 自己（30 个文件左右，不需要 node）。可选**组合 [Trellis](https://github.com/mindfold-ai/Trellis)（固定 0.6.17）**：Trellis 管一个任务怎么做（PRD、设计、实现和检查子 agent、工作日志、跨会话接续），agent-kit 管怎样算合格、怎样不崩（检查命令、hooks、CI 门禁、风险判断、跨任务复盘和清理）。新项目生成时加 `-d use_trellis=true` 打开；已有项目如果已经装了 Trellis，`adopt` 自动用组合模式，不重新安装。

核心思路：**机器能判断的全交给机器判断，每次出错都变成一条新的自动检查。** 人的时间用在方向、取舍和高风险改动上，不逐行审 agent 的代码。来源和论证见 `/workspace/research/agent-collab-workflow-answer-2026-12-06.md`。

## 用法

### 让 agent 来装

对 agent 说一句就行，新项目、已有项目都适用：

```sh
claude "按 /workspace/agent-kit/INSTALL.md 给这个项目装 agent-kit"
droid exec --auto medium "按 /workspace/agent-kit/INSTALL.md 给这个项目装 agent-kit"
```

`INSTALL.md` 告诉 agent 怎么判断是新项目还是已有项目、只问人哪几件事（几个人开发、代码放在哪、技术栈，其他用默认值）、用哪个命令装、装完做到什么程度、哪些事不能自己做（推送、改平台设置、删测试）。下面是人自己装的步骤。

### 自己装

```sh
uv tool install copier          # 一次性；Trellis 模式（-d use_trellis=true）还需要 node（npx）和 python3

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
/workspace/agent-kit/adopt <项目目录>            # 已装 Trellis 就组合，否则不用；可加 -d use_trellis=true -d team_mode=true 等
                                                 # 可加 --notes 注意事项.md：agent 从代码里看不出来的禁区和约定
cd <项目目录>
# 先看一遍 .agent-kit/ADOPT.md：核对「探测结果」，在「人补充的注意事项」里补上探测不到的事，提交
claude "按 .agent-kit/ADOPT.md 完成 agent-kit 接入"   # 或 droid exec --auto medium "…"，或交给任意 agent
scripts/doctor --strict && scripts/verify           # 然后开 PR / MR 让人看一遍
```

`adopt` 要求工作区干净，会从当前分支新建 `agent-kit-adopt` 分支，先把模板渲染到临时目录逐个比对，再在一个临时 worktree 里生成并提交，成功后才切到新分支。任何一步失败（比如原 settings.json 不是合法 JSON、离线时拉不到 Trellis）都会整体撤销：项目目录不动、分支删掉，修好原因直接重跑。和 agent-kit 同名的文件如果被 `.gitignore` 忽略了，adopt 一开始就停下，交给人处理。生成时：
- 项目自己拥有的文件不覆盖：`.gitignore`（只补条目）、`CLAUDE.md`（开头加一行 `@AGENTS.md`）、PR / MR 模板、CODEOWNERS、根 `.gitlab-ci.yml`、架构文档、smoke。
- 原 `AGENTS.md`、`.claude/settings.json`、`.factory/settings.json` 自动合并：前者并进 `AGENTS.md` 末尾的「原有的项目说明（待整理）」，后两者的权限和 hooks 并进新的 settings。
- 项目里有 `.factory/` 时自动选 `droid=true`，给 Droid 也配上 Stop hook；项目已经装了 Trellis 时自动用组合模式（不指定 `use_trellis` 的话），按 Trellis 实际配置的平台合并 hooks，不会凭空生成 `.claude/settings.json`；项目装的 Trellis 版本和 agent-kit 固定的不一样时，写进待人决定。
- 其他同名文件（如项目已有的 `scripts/check`）移到 `.agent-kit/legacy/`。agent-kit 的 CI 放在单独的文件里，不改项目原有的作业：GitHub 是 `.github/workflows/agent-kit.yml`；GitLab 是 `.gitlab/agent-kit.gitlab-ci.yml`，adopt 只在根 `.gitlab-ci.yml` 里加一条 include（见下面的「GitLab」）。
- 代码托管自动判断：有 `.gitlab-ci.yml` 或远端地址含 `gitlab` 就按 GitLab 生成，CI 镜像和 runner tags 沿用根 `.gitlab-ci.yml` 里第一处 `image`、`tags`。判断错了用 `-d vcs=github` 等覆盖。
- 写好接入任务 `.agent-kit/ADOPT.md`（Trellis 模式同时建 Trellis 任务，`prd.md` 指向 ADOPT.md，只留一份说明）。

**交接信息从哪来、放在哪。** 接入一个项目需要的信息分三路生成，分两类存放：

| 来源 | 内容 | 写到哪 |
|---|---|---|
| adopt 自动探测 | 安装、lint、测试命令（按锁文件、依赖、pyproject/package.json、pre-commit、CI 推断，每条带依据）；CI 平台；主干分支；Trellis 平台；CI 里原样摘出的命令；可能不能改的目录（校验和文件、ruff/pre-commit 的排除项、生成文件） | 命令和分支进 `.agent-kit/copier-answers.yml`，`scripts/setup`、`check`、`verify` 直接按它生成；其余进 ADOPT.md「探测结果」 |
| 推断不了、要人拍板的 | 根 `.gitlab-ci.yml` 没法安全地自动加 include（`stages` 里没有 `test`、`include` 是单个字符串）、项目已有别处的 CODEOWNERS 或 MR 模板、远端默认分支和开发分支不一致、负责人没填、固定的工具版本和 agent-kit 默认参数冲突 | ADOPT.md「待人决定」 |
| 人补充（`--notes` 或交给 agent 前手写） | agent 从代码里看不出来、做错代价很大的事：按校验和发布的目录、有外部用户的接口、会碰真实设备的命令 | ADOPT.md「人补充的注意事项」，优先级最高 |

ADOPT.md 是一次性的。接入任务的最后一步把其中长期有效的内容落到长期位置：禁区和事实进 `AGENTS.md` 末尾的「本项目特有的注意事项」，能机械检查的写成检查，高风险目录进 `.agent-kit/risk-paths`，命令改动用 `scripts/kit set 键=值` 写进答案文件（手改答案文件不会生效，只改脚本则以后会冲突，见生成项目的 `docs/agent-kit.md`「改命令和其他参数」）。

### GitLab

生成时选 `vcs=gitlab`（默认 `github`；adopt 自动判断），PR 相关的说法都换成 MR，skills 用 `glab`：

- `.gitlab/agent-kit.gitlab-ci.yml`：`agent-kit-verify`（MR 和主干推送时跑 `scripts/setup` + `scripts/verify`）和 `agent-kit-risk`（只在 MR 上跑，用**目标分支上的** `scripts/risk` 和规则判断，`CI_MERGE_REQUEST_LABELS` 里有 `allow-test-weakening` 才放行测试削弱）。镜像和 runner tags 来自答案文件的 `ci_image`、`ci_tags`。
- 根 `.gitlab-ci.yml` 归项目所有：新项目生成一份只有 `stages: [test]` 和 include 的；已有项目只追加 `include: - local: .gitlab/agent-kit.gitlab-ci.yml`（已有 include 列表就插一项）。作业在 `test` 阶段，根文件的 `stages` 里没有 `test` 时 adopt 不改，写进待人决定。`scripts/doctor` 检查根文件有没有 include（`--strict` 下缺了算失败）。
- `.gitlab/CODEOWNERS`、`.gitlab/merge_request_templates/Default.md`、`.gitlab/issue_templates/task.md`。GitLab 只用第一个找到的 CODEOWNERS（根目录 → `docs/` → `.gitlab/`），doctor 检查的是生效的那一份。
- 要在 GitLab 上手动打开的设置（保护分支、「流水线必须成功」、`allow-test-weakening` 标签、代码所有者批准）列在生成项目的 `docs/agent-kit.md`。代码所有者批准是付费版功能，没有时 CODEOWNERS 只用来标明负责人。

新项目（`copier copy`）同样可以用 `install_cmd`、`lint_cmd`、`test_cmd`、`test_fast_cmd`、`build_cmd` 指定命令（多条每行一条，`-` 表示没有），留空就按技术栈生成默认命令。
生成后要改参数、或者模板改进后要升级，在项目里（先提交手上的改动）：

```sh
scripts/kit show                          # 看当前的答案
scripts/kit set test_cmd="uv run pytest -q" default_branch=develop   # 改参数，不升级模板
scripts/kit upgrade                       # 升级到模板最新发布的版本（最新 git 标签），--ref 指定版本
```

`scripts/kit` 包住的是 `copier update`（`set` 用 `--defaults --vcs-ref=:current: -d 键=值`，`upgrade` 用 `--defaults`），跑完列出改动的文件和留下的冲突标记。

## 装进项目的东西

| 层 | 文件 | 作用 |
|---|---|---|
| 入口 | `AGENTS.md`，`CLAUDE.md`（`@AGENTS.md`） | 所有 agent 共用的目录，≤100 行 |
| 知识 | `docs/architecture.md`、`docs/code-standards.md`、`docs/decisions/`、`LESSONS.md` | 写进仓库的才算数 |
| 判定 | `scripts/check`、`verify`、`smoke`、`risk`、`doctor` | 本地和 CI 同一个入口 |
| 参数和升级 | `scripts/kit`（`show`、`set 键=值`、`upgrade`） | 改命令、主干分支等参数，升级 agent-kit，不用记 `copier update` 的参数 |
| 早反馈 | `.githooks/pre-push`、`.claude/hooks/stop-check.sh` | 坏代码推不上去（推送的不是当前 HEAD、或已跟踪文件有未提交改动时先拒绝，因为 check 检查的是工作区）；Claude Code 和 Droid 在 check 不过时会被打回一次 |
| 最终判定 | `.github/workflows/agent-kit.yml`；GitLab 是 `.gitlab/agent-kit.gitlab-ci.yml`（根 `.gitlab-ci.yml` include 它） | `verify` + `risk`（用基线分支的规则评判 PR / MR） |
| 工作流 | `.agents/skills/`（`.claude/skills` 链接过去） | task-start、verify、ship、decision、retro、gc |
| 自我修正 | `retro`（每天）、`gc`（每周）、`scripts/ralph`、`loops/README.md` | 教训升级成检查；有上限的自动迭代 |
| 多人模式 | `.github/CODEOWNERS`（GitLab 是 `.gitlab/CODEOWNERS`）、任务认领、规则所有者 | 只多这三样 |

### Trellis 模式下怎么合在一起

Trellis 的 `init` 遇到已存在的 `AGENTS.md`、`.claude/settings.json` 会直接跳过，所以生成顺序是：先渲染 agent-kit，再 `trellis init`，最后 `scripts/sync-agent-config` 把两边合起来：

- `AGENTS.md`：Trellis 块 + AGENT-KIT 块（来源 `.agent-kit/AGENTS.kit.md`）+ 末尾的项目说明。只替换 AGENT-KIT 块，两边升级互不覆盖。
- `.claude/settings.json`：保留 Trellis 的 hooks，加上 agent-kit 的 Stop hook，以及 `trellis-check` 子 agent 结束时跑 `scripts/check` 的 SubagentStop hook。
- `.factory/settings.json`（Trellis 配了 Droid 时，即 `trellis init --droid`；生成时选 `droid=true` 会自动加上）：保留 Trellis 的 hooks，只加 Stop hook。Droid 的 SubagentStop 输入里没有子 agent 类型，matcher 也会被忽略，加上就会在每个子 agent（包括只读的 research）结束时都拦一次，所以不加。
- 配了哪些平台以 Trellis 实际生成的文件为准（`.trellis/.template-hashes.json`），没配的平台不生成 settings。
- skills：Trellis 的 `.claude/skills` 和 `.agents/skills` 内容不同，不能用符号链接；agent-kit 的 4 个 skill 两处各放一份。Codex 和 Droid 直接读 `.agents/skills`，不再复制。
- 去重：不装 `task-start`、`decision`（由 Trellis 的任务、PRD、design.md 代替）；保留 `verify`（走真实用户路径）、`ship`（Trellis 到本地提交为止）、`retro`、`gc`（跨任务，Trellis 没有）。
- 项目知识放在 `.trellis/spec/project/`（architecture、code-standards、verification），这一层 Trellis 不管，`trellis update` 不会覆盖。
- ruff 不检查 Trellis 自带的 Python 脚本；`scripts/risk` 把 `.trellis/tasks`、`workspace` 记为低风险，spec 记为中风险，Trellis 流程文件记为高风险。
- `scripts/doctor` 会检查合并状态。以后 `trellis update` 覆盖掉 agent-kit 的 hook，或有人直接改了 AGENT-KIT 块，doctor 会报错，`scripts/setup` 能修复。CI 里（设置了 `CI` 环境变量）`scripts/setup` 只装依赖、不做这种修复，否则提交进来的不一致会在 CI 里被悄悄修好、查不出来。

几个值得一提的设计：
- **`scripts/risk`** 按路径和改动内容给 PR 定风险等级。删除或放宽断言、新增 skip、删测试文件都会被识别为"测试被削弱"，CI 里没有 `allow-test-weakening` 标签就拦下。测试文件改名、挪目录按改名处理，不算删除；挪出测试目录才算削弱。`.agent-kit/risk-paths` 的规则行尾可以写注释。CI 运行的是**基线分支上的** risk 脚本和规则文件（workflow 文件本身仍来自 PR，改它要靠评审把关）。合并队列（`merge_group`）上 risk 作业直接给出通过结果，不会让必需检查卡住队列。
- **`scripts/doctor`** 检查这套协作配置本身：AGENTS.md 超长、引用了不存在的文件、skill 缺 frontmatter、CODEOWNERS 没覆盖规则文件、smoke 还没写，以及两类会偶发或只在某些机器上炸的 shell 写法（pipefail 下的 `| grep -q`；变量名后紧跟中文，macOS 自带的 bash 3.2 会把多字节字符读成变量名的一部分，`set -u` 下整个脚本挂掉）。它只检查 agent-kit 自己装的脚本，不管项目原有的 `scripts/` 文件。
- **`scripts/ralph`** 是有上限的 Ralph loop：每轮新会话，由 `scripts/verify` 判断完成与否（不信 agent 自己说完成）。连续两轮没有提交、或连续两轮同样的失败，就提前停止（判断「同样」时去掉测试耗时和临时路径；失败输出里没有 FAIL、error 之类的词时用最后几行比较）。`--agent claude` 的 Bash 白名单按项目生成：agent-kit 的脚本、git、答案文件里的 lint/测试/构建命令（可以加参数）、Trellis 的任务脚本、访问本机服务；还要别的用 `RALPH_CLAUDE_ALLOW` 追加。

## 自测

```sh
tests/selftest.sh
```

用模板生成真实项目（示例 todo CLI），验证 223 项：生成和初始化检查、故意改坏代码被 smoke 拦下（单元测试仍然是绿的）、风险判断和测试削弱识别、Stop hook、doctor 的各种损坏检测、ralph 的停止条件、pre-push 拦截、单人/多人/Node 模式生成、copier update 保留项目自己的改动；Trellis 模式下的合并结果、被覆盖后的检测和修复、SubagentStop hook、风险分级、升级 agent-kit 后 Trellis 块和项目说明都保留；已有项目接入时各类冲突文件的处理；doctor 发现偶发失败的 `| grep -q` 写法；doctor 发现变量名后紧跟中文的写法、发现 agent-kit 自己的脚本丢了可执行位、而不要求项目原有的 `scripts/` 文件可执行；Factory Droid：只配 Droid 的 Trellis 项目、Claude Code 和 Droid 同时配、不用 Trellis 时的 `.factory/settings.json`、Stop hook 在子目录触发、hook 丢失后 doctor 发现并由 setup 修复、已装 Trellis（只配 Droid）的项目接入；接入时的探测：pip + unittest + 固定旧版 ruff + GitLab 的项目（setup/check/verify 用项目自己的命令、不引入 uv 和 pytest，ADOPT.md 列出 CI 原样命令、校验和文件、ruff 排除项，按 GitLab 生成 CI 作业、CODEOWNERS、MR 模板并在根 `.gitlab-ci.yml` 末尾加 include，待人决定里有分支、ruff 排除，`--notes` 写进人补充的注意事项，没登记 Trellis 身份也能建任务），没有 lint 的项目不加 ruff、`-d` 覆盖探测结果，pnpm 项目用 package.json 已有的 scripts 并在 CI 装 pnpm；CI 里 `scripts/setup` 不修复生成文件、verify 能拦下；GitLab：生成的 CI 文件是合法 YAML、带 runner tags，CODEOWNERS 和风险规则覆盖 `.gitlab/`、`.gitlab-ci.yml`，doctor 发现根文件缺 include、检查生效的根目录 CODEOWNERS，在本地模拟 risk 作业（削弱测试没标签时失败、有标签放行、MR 改了 `scripts/risk` 也用目标分支的版本），Trellis + GitLab；已有 GitLab 项目根 CI 的几种写法（include 列表、`stages` 里没有 `test`、include 是单个字符串）；硬检查不误报、不漏报：测试文件改名不算削弱、挪出测试目录算，risk-paths 行尾注释，Stop hook 发现改坏的未跟踪文件（没有 md5sum 也行），pre-push 拒绝推送非 HEAD 和有未提交改动的情况，doctor 发现 copier 留下的冲突标记，按文档用 `copier update -d` 改命令，ralph 区分同样的和不同的失败、默认 claude 白名单含项目命令，adopt 失败后整体撤销、可以重跑，merge_group 上 risk 出结果；`scripts/kit`：工作区不干净、参数名写错、缺 `=` 时拒绝，一次改多个参数（含多行命令）不留冲突，`show` 不列内部字段，`upgrade` 保留 `set` 改过的命令和项目自己的改动；没装 Trellis 的项目接入时默认不用 Trellis，已装 Trellis 的自动组合、不重新安装，版本不同写进待人决定。

另外做过真实 agent 试用（未写进自测）：
- **Droid + Trellis（只配 Droid）**（2026-12-09）：`droid exec` 按要求留下一行 ruff format 不过的代码后想结束，Stop hook 打回（`.git/agent-kit-hooks.log` 记 `Stop exit=2`），Droid 按反馈修好，第二次 `Stop exit=0` 放行。
- **Claude Code + Trellis 模式**：headless、无人值守完成"加 done 命令"。它建了 Trellis 任务，写了 `prd.md` 和 `design.md`，派 `trellis-implement` 实现、`trellis-check` 检查（跑了 `scripts/check`，并故意改坏代码确认测试会失败），用 `trellis-update-spec` 补了 spec，提交前后都跑了 `scripts/verify`，然后跑了 `scripts/risk`，最后归档任务、写工作日志。另一次运行确认了 SubagentStop（trellis-check）和 Stop hook 都会触发（`.git/agent-kit-hooks.log` 有记录）。
- **已有 GitLab 项目接入**（2026-12-12）：在 agentservice 接入前的提交（`352beef`，pip + unittest + ruff 0.15、GitLab、runner tag `agent_ci`）的副本上跑 `adopt -d team_mode=true`，和手工接入的结果对比：自动判断出 GitLab，镜像 `python:3.12`、tag `agent_ci` 沿用项目的，根 `.gitlab-ci.yml` 只在末尾加 include、原有作业不动，CODEOWNERS 和 MR 模板放在 `.gitlab/`，doctor 只剩 smoke 和架构文档两项接入任务。对比时发现 CI 里的 `scripts/setup` 会把不一致的生成文件修好、让 doctor 查不出来，已改成 CI 里只装依赖。没有让 agent 接着完成接入任务，也没有在真实 GitLab runner 上跑过。
- **已有项目接入**：在 agent-memory-hub 的副本上（另外加了一份 CLAUDE.md、settings.json 和 ci.yml，模拟已有配置）跑 `adopt`，再让 Claude Code 无人值守地完成接入任务。它沿用了项目原有的 `unittest`，没有引入 ruff、pytest，还把"只用标准库"这条规则写成了检查脚本；smoke 起真实服务，走"采集 → 查询 → 脱敏 → trace"并测了 403；故意关掉脱敏，测试和 smoke 都拦下了。项目原有测试和 CI 没动。复跑时发现它写的 smoke 有偶发失败（pipefail 下 `curl | grep -q`），于是把这类写法加进了 doctor 和硬规则；对这个项目 `copier update` 后，doctor 也指出了那一行。
- **Codex + Trellis 模式**：能按顺序说出组合后的流程和完成定义，并分清哪些 skill 来自 Trellis、哪些来自 agent-kit。
- **Claude Code**：headless 完成"加 done 命令"。它读了 AGENTS.md 和 skills，写了决策记录，补了测试和 smoke，故意改坏代码证明检查有效，只报告了实际跑过的命令。Stop hook 也正常触发。
- **Codex**：从 `.agents/skills/` 发现了全部 6 个 skill，能正确说出完成的定义和该跑的命令。

## 已知限制

- Trellis 模式下，Trellis 的提交步骤会自动生成归档和日志提交，这两个提交不带项目的提交约定；Trellis 默认会在开任务、开工、提交前等人确认，交互使用时保留，无人值守时用提示里的「无人值守」跳过。
- Codex 的 Trellis hooks 要在 `~/.codex/config.toml` 打开 `features.hooks` 并 `/hooks` 批准一次，否则只能靠 Codex 自己读文件（会降级但能用）。
- Stop hook 给 Claude Code 和 Droid 配了。Codex 等其他 agent 靠 pre-push hook 和 CI 兜底；Codex 的 hooks 格式还没验证。
- Droid 的子 agent（包括 trellis-check）结束时没有 hook 检查，只靠它自己跑 `scripts/check`、主会话的 Stop hook 和 pre-push。
- DeepSeek Harness 没有实测，它读 AGENTS.md，应能用，未确认。
- 分支保护、合并队列、CODEOWNERS 强制审批，需要在 GitHub / GitLab 仓库设置里手动打开（清单在 `docs/agent-kit.md`）。GitLab 的代码所有者批准、合并列车是付费版功能。
- GitLab 的 CI 作业只在本地模拟过（解析 YAML、用 GitLab 的环境变量跑 risk 作业的脚本），没在真实 runner 上跑过；`CI_MERGE_REQUEST_LABELS` 在流水线创建时取值，加标签后要新建流水线。
- `scripts/risk` 是启发式判断：断言计数靠正则，不同测试框架可能漏判或误判。它的作用是把可疑改动标出来交给人确认，不能替代人的判断。
- 内置的栈只有 Python（uv + ruff + pytest）和 Node（npm）；其他栈选"其他"，自己填命令。
- 生成的脚本在 macOS 自带的 bash 3.2 上可用（`check`、`verify`、`smoke`、`risk`、`doctor` 都跑过）。Stop hook 和 `ralph` 的指纹改用 `git hash-object`，不再依赖 macOS 默认没有的 `md5sum`，但还没在 macOS 上实测；`tests/selftest.sh` 本身用了 GNU sed 和 bash 4 的写法，只能在 Linux（或装了 GNU 工具的机器）上跑。
- 每日 retro、每周 gc 的定时触发需要自己配（`loops/README.md` 给了 `/loop`、cron、`claude -p`、`codex exec` 的写法），没有自动安装。
