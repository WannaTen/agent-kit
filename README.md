# agent-kit

**agent-kit 帮项目建立、执行和持续改进适合自己的工程质量体系。** 在 AI 高速、并行开发时，让功能回归尽早暴露、模块边界保持清晰、后续修改和接手的成本可控。

## 设计原则

AI 负责快速实现。启用 [Trellis](https://github.com/mindfold-ai/Trellis) 时，由它组织从规划到实现和检查的开发流程。agent-kit 负责把项目的质量要求落实到测试、审核和 CI。人决定关键取舍和可接受的风险。

| 目标 | 怎样判断 | 现有手段 |
|---|---|---|
| 功能正确性 | 用户能否完成任务？失败路径和旧行为是否符合预期？ | 项目测试、真实入口 smoke、测试削弱检测、按风险独立审核 |
| 架构一致性 | 改动是否遵守模块职责、依赖方向、数据归属和对外契约？ | 项目架构规范、项目提供的测试或 lint、审核与人工确认 |
| 长期可维护性 | 同类缺陷是否反复出现？下一次修改是否更容易理解、验证和回退？ | 用 `retro` 追查返工根因，按需用 `gc` 排查重复实现、失效约束和接手障碍 |

**先检验已有能力，再决定是否复用。** 沿一条用户路径和一次典型修改，核实能否防住具体误改。保障有效就保留，局部漏检先补强。反复返工指向同一个设计缺陷时，比较继续修补与分阶段重构的代价。先用测试保护行为，逐步迁移，确认回退和兼容条件后移除旧路径。

**控制日常成本。** [质量体系建设指南](guides/quality.md)留在工具库，接入和专项评估时按需使用。项目只保留适用的规范、测试和执行入口。已有工具或技能能解决的问题不增加角色和流程。复盘时比较拦截效果、误报、等待和维护成本。

例如，项目规定 CLI 只能经服务层访问存储。直接访问存储也可能返回正确结果，功能测试和 smoke 都会通过。`doctor` 能检查架构文档是否就位，`risk` 能标记敏感路径。要自动拦住这类越界依赖，可在项目现有测试或 lint 中检查依赖方向，让 `scripts/verify` 和 CI 一起执行。

**并行开发的边界。** 代码冲突交给 AI 和 Git 处理，agent-kit 不另建任务调度或文件锁。同步目标分支后重新验证合并结果，保留合并后目标分支的 CI 检查。两边各自通过测试，合在一起仍可能改变用户行为。

## 评估一个项目

只读探查可在接入前或接入后使用，仅需 Git 和 Python。普通接入已包含同一批线索。

```sh
/workspace/agent-kit/adopt --assess /path/to/project
```

命令只查本地 HEAD 的 Git 对象，列出候选规范、测试、CI 和可能放行失败的位置。它不读取未提交修改、不运行项目、不判定质量。文件名和关键词会漏报、误报，例如允许失败的作业可能只是实验。按[建设指南](guides/quality.md)核对调用路径、断言、实际执行和历史问题。

已接入本版的项目可以直接问 agent “用 gc 只读评估配置保存的可维护性，模拟新增一个可选字段。给出已有保护、优先改进和复测方法。” 有历史时可用 `retro` 核实复发原因。无需重新安装、访问工具库或另建报告。见[实施阶段和验收](ROADMAP.md)。

## 需求与方案选择

日常从 `AGENTS.md` 和项目禁区开始，按任务读取相关规范。问答和原任务里的错字修订不额外建任务。交付时再加载验证和合并流程。来源和论证见 `/workspace/research/agent-collab-workflow-answer-2026-12-06.md`。

需求不清或要出方案时，按生成项目的 `.agent-kit/planning.md` 先核实底层目标。若范围、成本或风险偏好会改变选择，agent 用 Ask User 给出推荐项和取舍，等用户选择。已有明确偏好时不重复询问。明确的小修复只核实根因和影响，普通功能简要比较可行做法。有实质设计空间、涉及架构或重大取舍时，借鉴其他领域，比较三版可行方案，用反例检验首选。可行做法不足三种时说明原因。

轻量模式由 `task-start` 和 `decision` 引用同一份规则。组合模式在 `trellis-brainstorm` 中使用，结论进入原有规划文件和最终审批，不修改 Trellis 自带技能。

## 用法

用 [Copier](https://copier.readthedocs.io/) 生成，模板改进后可以同步到已有项目。默认只装 agent-kit，轻量模式无需 Node。组合 Trellis（固定 0.6.17）时可用 PRD、设计、实现和检查子 agent、工作日志及跨会话接续。新项目生成时加 `-d use_trellis=true` 打开。已有项目如果已经装了 Trellis，`adopt` 自动用组合模式，不重新安装。

### 安装可选的全局命令

需要 Git、Python 3，更新项目还需要 Copier。首次安装在本工具库目录中执行。已有项目不必重新接入，日常开发和 CI 仍只依赖项目自己的入口。

```sh
uv tool install copier        # 已装可略过
./agent-kit upgrade           # 从官方 Git 仓库安装最新稳定版
mkdir -p "$HOME/.local/bin"
ln -s "$HOME/.local/share/agent-kit/agent-kit" "$HOME/.local/bin/agent-kit"
agent-kit version            # 请确保 ~/.local/bin 已在 PATH
```

全局命令和模板共用一份独立 Git 仓库，默认放在 `~/.local/share/agent-kit`。只选 `vX.Y.Z` 稳定标签，保留历史标签以供三方合并。安装到其他位置时先设置并保留 `AGENT_KIT_HOME`，相应调整链接。已有同名命令时先核对来源。不要把开发仓库设为安装目录。

首次安装也可用 `./agent-kit upgrade --source /可信的模板仓库` 指定含新旧标签的本地 Git 仓库，或指定可信 HTTPS 地址。后续从同一来源升级。用离线包作来源时需保留该目录，补齐新标签后全局命令才能发现新版。不同来源用不同的安装目录。详见[参数和升级](#参数和升级)。

### 让 agent 来装

对 agent 说一句就行，新项目、已有项目都适用：

```sh
claude "按 /workspace/agent-kit/INSTALL.md 给这个项目装 agent-kit"
droid exec --auto medium "按 /workspace/agent-kit/INSTALL.md 给这个项目装 agent-kit"
```

`INSTALL.md` 告诉 agent 怎么判断是新项目还是已有项目、只问人哪几件事（几个人开发、代码放在哪、技术栈，其他用默认值）、用哪个命令装、装完做到什么程度、哪些事不能自己做（推送、改平台设置、删测试）。下面是人自己装的步骤。

### 自己装

```sh
uv tool install copier          # 项目和 CI 需要 git、bash 和 python3，Trellis 还需要 node（npx）

# 新项目（已有代码的仓库用下方 adopt）
copier copy --trust /workspace/agent-kit my-project
cd my-project
git init   # 已有仓库跳过
# Python：uv init --package && uv add --dev pytest
# Node：  npm init -y
scripts/setup
# 写 scripts/smoke、架构文档（Trellis 模式在 .trellis/spec/project/architecture.md，否则 docs/architecture.md），然后：
scripts/doctor --strict && scripts/verify
```

初始化验收清单在生成项目的 `docs/agent-kit.md`。Copier 默认取最新发布标签。试用未发布版本时，新项目传 `--vcs-ref HEAD`，已有项目给 `adopt` 传 `--ref HEAD`，核对所选模板版本。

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
- 首次接入原样保留已有代码规范、Trellis 项目索引和验证说明。接入 agent 核对内容、补齐缺口和链接。以后模板变更走 Copier 合并，升级预览中核对定制和冲突。
- 原 `AGENTS.md`、`.claude/settings.json`、`.factory/settings.json` 自动合并：前者并进 `AGENTS.md` 末尾的「原有的项目说明（待整理）」，后两者的权限和 hooks 并进新的 settings。
- 项目里有 `.factory/` 时自动选 `droid=true`，给 Droid 也配上 Stop hook；项目已经装了 Trellis 时自动用组合模式（不指定 `use_trellis` 的话），按 Trellis 实际配置的平台合并 hooks，不会凭空生成 `.claude/settings.json`；项目装的 Trellis 版本和 agent-kit 固定的不一样时，写进待人决定。
- 其他同名文件（如项目已有的 `scripts/check`）移到 `.agent-kit/legacy/`。agent-kit 的 CI 放在单独的文件里，不改项目原有的作业：GitHub 是 `.github/workflows/agent-kit.yml`；GitLab 是 `.gitlab/agent-kit.gitlab-ci.yml`，adopt 只在根 `.gitlab-ci.yml` 里加一条 include（见下面的「GitLab」）。
- 代码托管自动判断：有 `.gitlab-ci.yml` 或远端地址含 `gitlab` 就按 GitLab 生成，CI 镜像和 runner tags 沿用根 `.gitlab-ci.yml` 里第一处 `image`、`tags`。判断错了用 `-d vcs=github` 等覆盖。
- 写好接入任务 `.agent-kit/ADOPT.md`（Trellis 模式同时建 Trellis 任务，`prd.md` 指向 ADOPT.md，只留一份说明）。

**Trellis 角色分工。** `adopt` 只在终端列出 PATH 中找到的 `codex`、`claude`、`droid`，不启动客户端。执行 ADOPT.md 的 agent 先核对实际客户端、模型列表、已有配置和派发能力，再请你选择每个角色。可回答“规划用当前 Codex，开发用 Codex 的模型 B，检查继承主会话，调研沿用原配置”，也可自填或暂不配置。

例如确认用 Codex 开发后，接入 agent 在项目的 `.codex/agents/trellis-implement.toml` 中设置 `model`。只有客户端加载并实际调用该角色时才生效。Trellis 0.6.17 的 Codex 派发模式默认为 `auto`，选用 `inline` 时开发和检查留在主会话。跨客户端分工需要另行交接。无人值守时保留原配置，未验证项写进接入报告，不为验证发起付费调用。

**架构一致性。** `adopt` 按文件名提示已有架构文档、边界测试和依赖规则。接入 agent 核对实际调用和测试范围，缺口按确认的方案补齐。报告区分反例验证通过、仅配置和人工审核。历史例外按具体依赖记录，避免用数量抵消新增违规。见生成项目 `docs/agent-kit.md` 的「架构一致性」和 [Python 测试示例](tests/fixture-python/architecture.py)。

**交接信息从哪来、放在哪。** 接入一个项目需要的信息分三路生成，分两类存放：

| 来源 | 内容 | 写到哪 |
|---|---|---|
| adopt 自动探测 | 安装、lint、测试命令（按锁文件、依赖、pyproject/package.json、pre-commit、CI 推断，每条带依据）；CI 平台；主干分支；Trellis 平台；CI 里原样摘出的命令；可能不能改的目录（校验和文件、ruff/pre-commit 的排除项、生成文件） | 命令和分支进 `.agent-kit/copier-answers.yml`，`scripts/setup`、`check`、`verify` 直接按它生成；其余进 ADOPT.md「探测结果」 |
| 推断不了、要人拍板的 | 根 `.gitlab-ci.yml` 没法安全地自动加 include（`stages` 里没有 `test`、`include` 是单个字符串）、项目已有别处的 CODEOWNERS 或 MR 模板、远端默认分支和开发分支不一致、负责人没填、固定的工具版本和 agent-kit 默认参数冲突 | ADOPT.md「待人决定」 |
| 人补充（`--notes` 或交给 agent 前手写） | agent 从代码里看不出来、做错代价很大的事：按校验和发布的目录、有外部用户的接口、会碰真实设备的命令 | ADOPT.md「人补充的注意事项」，优先级最高 |

ADOPT.md 是一次性的。接入任务的最后一步把其中长期有效的内容落到长期位置：项目约束进 `.agent-kit/project-rules.md`，启动方式等事实留在 README 或 `AGENTS.md` 末尾，能机械检查的写成检查，高风险目录进 `.agent-kit/risk-paths.local`，命令改动用 `scripts/kit set 键=值` 写进答案文件（手改答案文件不会生效，只改脚本则以后会冲突，见生成项目的 `docs/agent-kit.md`「改命令和其他参数」）。

### 纯文档分流

接入项目的 `.agent-kit/ci-exempt` 独立于审核白名单，默认空。先查原有 CI、打包和发布流程，排除被构建、示例测试、提示词或文档站点使用的文件。确认安全后，按行写入仓库相对路径，只支持普通 Markdown 文件和以 / 结尾的目录。例如一个不把 README 打进包的项目可以写入以下内容。

```text
README.md
docs/user-guide/
```

| 配置 | 普通 PR/MR 全部命中低风险文档时 |
|---|---|
| 空名单 | 保持全量 |
| 只列路径 | 保留检查结果，运行严格自检、冲突标记检查、风险和审核作业，跳过安装依赖、构建、测试与 smoke |
| 路径加一行 `@native` | 项目确认无需整套检查时，提前过滤已同步的文件。GitHub 不启动该 PR 工作流，GitLab 不调度这三个 MR 作业 |

在接入项目根目录执行以下命令。同步只更新 agent-kit 管理的 CI 生成区，其他工作流仍按原有规则运行。

```sh
scripts/kit ci                    # 生成并核对 git diff，名单和 CI 一起提交
scripts/kit ci --check            # 只读检查同步状态，doctor 也会执行
scripts/kit ci --plan origin/main # 按实际合并目标预判当前 HEAD
```

预判输出 `native` 表示命中已同步的提前过滤规则，`docs` 表示作业内轻量验证，`full` 表示全量。不读取工作区未提交的改动，也不查询平台设置。

**提前过滤需明确启用**。GitHub 若要求 verify 或 risk 成功，跳过工作流会让合并等待。GitLab 需支持 `rules:changes:regexp`（19.2 起），且项目允许没有相应作业。启用「流水线必须成功」、使用严格审核或无法确认时，保留检查结果。无需为此调整分支保护。详见 [GitHub 过滤行为](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/skip-workflow-runs) 和 [GitLab 规则](https://docs.gitlab.com/ci/yaml/#ruleschangesregexp)。

平台只能看路径，无法识别同名文件的内容、权限或类型变化。同步时将目录展开为 Git 索引内符合条件的具体文件，避免整个目录被放行。新增文档先走作业内判定，再次同步后可提前过滤。平台规则无法表达时保留作业。风险规则、名单或生成区变更后重新同步。清空名单并同步即可恢复全量。

作业内按目标分支的名单和风险规则检查整批差异，包含删除和改名两端。混合代码、规范、规则变动或判断失败时执行全量。分支推送、合并队列、GitLab 合并结果流水线和本地验证保持原范围。

### GitLab

生成时选 `vcs=gitlab`（默认 `github`；adopt 自动判断），PR 相关的说法都换成 MR，skills 用 `glab`：

- `.gitlab/agent-kit.gitlab-ci.yml` 的 `agent-kit-verify` 默认在 MR 和配置范围内的分支推送时跑 `scripts/setup` 与 `scripts/verify`。MR 还会用目标分支的脚本和规则检查风险与审核报告。只有 `CI_MERGE_REQUEST_LABELS` 里有 `allow-test-weakening` 才放行测试削弱。纯文档可按上节分流。镜像和 runner tags 来自答案文件的 `ci_image`、`ci_tags`。
- 根 `.gitlab-ci.yml` 归项目所有：新项目生成一份只有 `stages: [test]` 和 include 的；已有项目只追加 `include: - local: .gitlab/agent-kit.gitlab-ci.yml`（已有 include 列表就插一项）。作业在 `test` 阶段，根文件的 `stages` 里没有 `test` 时 adopt 不改，写进待人决定。`scripts/doctor` 检查根文件有没有 include（`--strict` 下缺了算失败）。
- `.gitlab/CODEOWNERS`、`.gitlab/merge_request_templates/Default.md`、`.gitlab/issue_templates/task.md`。GitLab 只用第一个找到的 CODEOWNERS（根目录 → `docs/` → `.gitlab/`），doctor 检查的是生效的那一份。
- 要在 GitLab 上手动打开的设置（保护分支、「流水线必须成功」、`allow-test-weakening` 标签、代码所有者批准）列在生成项目的 `docs/agent-kit.md`。代码所有者批准是付费版功能，没有时 CODEOWNERS 只用来标明负责人。

新项目（`copier copy`）同样可以用 `install_cmd`、`lint_cmd`、`test_cmd`、`test_fast_cmd`、`build_cmd` 指定命令（多条每行一条，`-` 表示没有），留空就按技术栈生成默认命令。
### 接入后怎么看效果

打开项目里的 `docs/agent-kit-setup.md`。接入 agent 需要把实际改动、沿用的命令、smoke 反例、未生效的能力和人工事项写进去。保留接入时的记录，后续状态通过命令查询。

```sh
scripts/kit rules                     # 仓库专属规则、风险路径和专项规范位置
scripts/kit status                    # 本地配置、自检、目标和待确认项
scripts/kit status --customizations   # 需要 Copier 和原模板，列出相对原模板有变化的文件
```

### 轮换开发分支、发布分支

单主干项目默认沿用 `default_branch`。多分支项目一次性设置直推 CI 范围，例如在干净工作区运行以下命令，核对生成结果并提交。

```sh
scripts/kit set default_branch=main 'protected_branches=main dev_* release_*'
```

`protected_branches` 是完整的直推 verify 范围，空格分隔，单个 `*` 不跨 `/`。填写后要逐任务指定合并目标。仅需要逐任务确认时设 `require_target=true`。这些选项不会修改托管平台权限。PR/MR 检查仍以实际目标为准。

在任务分支上执行以下命令。分支轮换后只更新受影响的任务，无需重新生成脚本。

```sh
git fetch --prune origin
scripts/kit target dev_1224          # 记录到本地 Git 分支配置
scripts/kit target                   # 查看，--clear 清除，--new 为新任务查询默认值
scripts/risk                         # 对照任务目标，也可显式指定 --base origin/dev_1224
```

在新机器上需要重新确认。已有 PR/MR 时由 ship skill 核对平台目标，脚本不会自行联网查询。目标不明时停下来确认。创建 worktree 前先确定目标，不从 upstream 或分支日期推断。合并方式遵循项目规则。

### 参数和升级

先提交手上的改动，阅读 [版本变化](CHANGELOG.md)，确认信任模板来源和项目脚本。

#### 用全局命令更新

```sh
agent-kit status --check             # 本地版本、上游稳定版、当前项目版本和对齐待办
agent-kit upgrade --dry-run          # 预览本机升级
agent-kit upgrade                    # 更新本机 CLI 和模板，不修改任何接入项目
# 在需要更新的项目中
agent-kit update --dry-run --diff    # 预览项目文件、定制和对齐任务
agent-kit update                     # 更新到本机版本
git status --short
git diff
agent-kit doctor --strict && scripts/verify
```

- `agent-kit status` 默认只看本地，`--check` 才查上游。安装目录有改动时升级会停止，工具不会自行清理或覆盖。
- 指定本地版本可用 `agent-kit upgrade --ref v0.6.2`。给两次 `update` 加相同的 `--ref v0.6.2`，本机已换版时会拒绝应用。全局命令拒绝降级。使用开发提交的项目请从包含原提交的模板仓库走下方项目入口。
- 全局入口用本机模板重建项目原版和目标版，不把个人安装路径写入团队的 Copier 答案。原路径失效时仍可用 `agent-kit set 键=值` 改参数，或用 `agent-kit status --customizations` 核对定制。缺少旧标签时先补齐可信来源并重新 `agent-kit upgrade`。
- 从 `v0.4.0` 升级可直接用全局命令。旧版没有审核策略选项时保留 `strict`。已有明确配置的项目沿用原值。新项目仍默认 `adaptive`。

#### 升级后由用户发起工作流对齐

每次项目版本变化，在同一份补丁中留下一个待办。轻量模式用 `.agent-kit/UPDATE.md`。组合模式调用 Trellis 创建未启动的任务，说明在 `.trellis/tasks/*-align-agent-kit*/prd.md`。创建过程不读取项目的任务钩子，不切换当前任务。Trellis 命令不可用时会提示并回退到轻量待办。随升级一起提交。新装、只更新本机、改参数或同版重跑都不会新建任务。

连续升级沿用未完成的任务，更新迁移范围和适用事项，保留原始起点、笔记和进度。用 `agent-kit status` 或 `scripts/kit status` 查看位置。待办不触发 agent，也不阻止开发和 CI。准备好时告诉项目 agent：

> 请执行 agent-kit 升级后的工作流对齐任务，按当前版本的完整要求审核项目工作流和文档，先给出证据与改进计划，再按授权落实并验证。

审核步骤在生成项目的 `docs/agent-kit.md`「升级后全盘审核」。只读阶段复用 `gc`，结合 `retro` 核实反复失效的保障，交付时用 `ship` 核对实现和文档。长期规范更新到已有权威位置，Trellis 项目按层维护 spec。

#### 查看迁移事项和结项

`v0.6.1` 起，更新时根据[版本清单](migrations/README.md)汇总跨过的版本，按项目的协作方式、Trellis、技术栈、平台和审核策略筛选。旧待办从最早未完成的版本开始。预览会比较合并前后的审核策略、默认分支、直推范围、目标确认和两份白名单。升级自动放宽审核、取消目标确认、移除直推范围或增加豁免时拒绝写回。显式改参会提示潜在影响。仍需人工核对自定义流水线、实际权限和分支保护。

```sh
agent-kit align                                 # 查看适用项、验收办法和已有决定
agent-kit align done v0.5.0/review "核对 strict 和审核名单，见评审记录"
agent-kit align unknown v0.5.0/owners "尚无平台权限，待核实"
agent-kit align skip v0.5.1/docs "文档参与构建，保持全量验证"
agent-kit align complete "核心路径、误改和回退结果见任务验收记录"
```

以上 ID 为示例，只处理实际列出的事项。项目内可用同参数的 `scripts/kit align`。必需项待确认或任何事项标为未验证时，不能结项。未知项有依据后用同一个 ID 更新。可选项默认不阻塞。完成全盘审核并记录验收依据后，再归档 Trellis 任务或移除轻量待办。将 `.agent-kit/alignment.json` 随项目提交。它保留最近一次对齐版本、决定依据和当前未结事项，更早的历史查 Git。仅升级、删除任务或归档都不会记为通过，旧项目无记录时显示「未记录」。

#### 按提交盘点和复验

从 `v0.6.2` 起，全局命令和项目内的 `scripts/kit align audit` 都能按需盘点。没有对齐任务也可使用。全局入口使用本机安装的工具，项目入口使用仓库中的脚本。

```sh
agent-kit align audit               # 查看项目 HEAD 的检查和规范线索
agent-kit align audit HEAD~3        # 示例，换成改进前的项目提交
```

命令只读本地 Git 对象，不执行项目测试、不写任务、不触发 CI。按文件名列出架构、项目规范、测试、CI 和交付规则的候选，提示可能放行失败的位置。指定基线时还列出增删和修改。每组最多展示 10 项。未提交改动、非标准路径、外部配置和真实平台要求需要另查。

让项目 agent 用 `gc` 对照手册和项目现有约束，结合 `retro` 选历史故障。按授权在隔离副本中分别复验改进前后的正常路径、同一误改和恢复。只有预期断言捕获错误才算拦截。用 `ship` 核对证据，再决定是否结项。见[复验示例](guides/quality.md#6-升级后复验同一个问题)。

#### 使用项目内入口

```sh
scripts/kit show                          # 看当前的答案
scripts/kit set test_cmd="uv run pytest -q" default_branch=develop   # 改参数，不升级模板
scripts/kit upgrade --dry-run --diff      # 看完整差异，省略 --diff 只看文件和风险
scripts/kit upgrade                       # 升级到模板最新发布的版本（最新 git 标签），--ref 指定版本
```

`scripts/kit upgrade` 保留原有含义，按记录的模板源更新当前项目。本地模板仓库须先取得新标签。全局和项目入口都在临时 Git 副本执行 Copier，比较旧模板和项目文件，列出新增、修改、删除以及涉及定制的文件。新版入口在跨版本写回前运行副本自检，正式执行只应用当次检查过的补丁。两次调用间版本可能变化，建议预览和升级指定同一个已发布标签。预览也会运行受信任模板的任务，可能访问网络或缓存。只复制已提交的文件，不复制忽略文件、本地依赖和凭据。

发现冲突、补丁残留或删除定制时停止。看完整差异，将项目规则迁到 `.agent-kit/risk-paths.local` 等项目自有文件，提交后重试。确认删除某个定制文件才加 `--allow-delete 相对路径`。自动合并仍可能改变语义，核对差异后跑 `scripts/doctor --strict` 和 `scripts/verify`，用项目固有的反例复验关键行为。

#### 从 v0.4.0 首次升级

**不要给旧版项目的 `scripts/kit upgrade --ref …` 追加 `--dry-run`。旧脚本会忽略尾部参数并直接写入。** 优先用全局命令。未安装时，在项目根目录调用新版模板里的入口。下例假设 `KIT` 是包含新旧标签的干净 Git 仓库。

```sh
KIT=/新版解压位置/agent-kit
"$KIT/template/scripts/kit" upgrade --source "$KIT" --ref v0.6.2 --dry-run --diff
# 确认后再执行
"$KIT/template/scripts/kit" upgrade --source "$KIT" --ref v0.6.2
scripts/kit status
git status --short
git diff
scripts/doctor --strict && scripts/verify
```

`--source` 会让后续更新使用新路径，适用于旧路径已失效的项目。旧版的 `default_branch` 会保留。升级涉及架构风险提级时，使用新版模板的入口可保留旧 `risk-paths` 末尾原样追加的规则。改过原规则导致冲突时请先核对差异。提交升级后按上节调整默认分支和直推范围，将项目规则逐步移到 `risk-paths.local`，先核对首条匹配顺序。旧项目请根据接入提交补录报告。

### 添加仓库专属规则

直接编辑项目里的 `.agent-kit/project-rules.md`，随代码提交。项目自己维护这份文件，接入、改参数和升级时保留已有内容。例子如下。

```markdown
## 开发与测试

- 集成测试只使用临时数据库。启动前核对数据库名以 test_ 开头。
- vendor/ 下的文件按校验和发布，禁止批量格式化。更新流程见 [操作手册](../OPERATIONS.md)。
```

`scripts/kit rules` 展示文件内容、项目自定义风险路径和相关规范位置。已有架构或编码规范只需链接，不必搬迁。旧项目升级后请核对原有约束，脚本不会自动重写已有说明。接入时通过 `adopt --notes` 提供的注意事项由接入 agent 核实后整理。

项目规则保持简短，开工时只跟进相关链接。Trellis 按实现和检查各自的需要补充上下文。文字约束由人和 agent 遵守，可自动验证的部分再写成检查或测试。项目规则变更默认高风险，多人模式下 `doctor` 核对 `/.agent-kit/` 或规则文件本身的负责人。

### 规范维护与审批

日常任务默认只读项目规范。收尾时判断长期约束是否变化、是否有证据纠正错误，或是否由复盘提炼规则。新增文件、修复一次 bug、增加功能开关本身都不要求改架构文档。Trellis 3.3 可以得出无需更新的结论。具体边界见生成的 `AGENTS.md`，实现细节归任务设计，用法归 README。

`ship` 同时检查遗漏和过度记录。只有改动规范的 PR/MR 才单列「规范变更」。`gc` 定期识别重复说明，独立提交精简建议。轻量模式的架构与代码规范、Trellis 的项目层规范默认高风险。项目规则优先，注意核对 `.agent-kit/risk-paths.local` 中的宽泛匹配。

**多人项目升级**会保留项目原有架构文档、PR/MR 模板和 CODEOWNERS。请核对架构和代码规范的负责人。Trellis 项目还需覆盖 `/.trellis/spec/project/index.md`、`/.trellis/spec/project/verification.md`。可给每个文件单列负责人，也可给同一负责人管理的目录写一条 `/.trellis/spec/project/ @team`，用实际负责人替换示例。缺失时 `doctor` 会报错。它只检查显式条目和直接上级目录，无法验证平台上的权限、复杂匹配或审批状态。高风险提示不会自动阻止合并，需在实际目标分支开启代码所有者审批或人工确认。

## 装进项目的东西

| 层 | 文件 | 作用 |
|---|---|---|
| 入口 | `AGENTS.md`，`CLAUDE.md`（`@AGENTS.md`） | 所有 agent 共用的目录，≤100 行 |
| 知识 | `docs/architecture.md`、`docs/code-standards.md`、`docs/decisions/`、`LESSONS.md` | 写进仓库的才算数 |
| 判定 | `scripts/check`、`verify`、`smoke`、`risk`、`doctor` | 本地和 CI 共用全量验证入口，普通 PR/MR 可单独配置文档分流 |
| 参数和升级 | `scripts/kit`（`rules`、`status`、`target`、`show`、`set`、`upgrade`） | 改命令、主干分支等参数，升级 agent-kit，不用记 `copier update` 的参数 |
| 早反馈 | `.githooks/pre-push`、`.claude/hooks/stop-check.sh` | 启用后在推送前检查工作区（推送的不是当前 HEAD、或已跟踪文件有未提交改动时先拒绝，因为 check 检查的是工作区）；Claude Code 和 Droid 在 check 不过时会被打回一次 |
| 最终判定 | `.github/workflows/agent-kit.yml`；GitLab 是 `.gitlab/agent-kit.gitlab-ci.yml`（根 `.gitlab-ci.yml` include 它） | `verify` + `risk`（用基线分支的规则评判 PR / MR） |
| 工作流 | `.agents/skills/`（`.claude/skills` 链接过去） | task-start、verify、ship、decision、retro、gc |
| 持续治理 | `gc` 深度分析、`retro` 专项复盘（默认只读） | 可维护性、架构演变、分阶段重构建议、PR/MR 瓶颈、共性根因和治理效果 |
| 自我修正 | `retro`、`gc`（按需或定时）、`scripts/ralph`、`loops/README.md` | 教训升级成检查；有上限的自动迭代 |
| 多人模式 | `.github/CODEOWNERS`（GitLab 是 `.gitlab/CODEOWNERS`）、任务认领、规则所有者 | 只多这三样 |

### Trellis 模式下怎么合在一起

Trellis 的 `init` 遇到已存在的 `AGENTS.md`、`.claude/settings.json` 会直接跳过，所以生成顺序是：先渲染 agent-kit，再 `trellis init`，最后 `scripts/sync-agent-config` 把两边合起来：

- `AGENTS.md`：Trellis 块 + AGENT-KIT 块（来源 `.agent-kit/AGENTS.kit.md`）+ 末尾的项目说明。只替换 AGENT-KIT 块，两边升级互不覆盖。
- `.claude/settings.json`：保留 Trellis 的 hooks，加上 agent-kit 的 Stop hook，以及 `trellis-check` 子 agent 结束时跑 `scripts/check` 的 SubagentStop hook。
- `.factory/settings.json`（Trellis 配了 Droid 时，即 `trellis init --droid`；生成时选 `droid=true` 会自动加上）：保留 Trellis 的 hooks，只加 Stop hook。Droid 的 SubagentStop 输入里没有子 agent 类型，matcher 也会被忽略，加上就会在每个子 agent（包括只读的 research）结束时都拦一次，所以不加。
- 配了哪些平台以 Trellis 实际生成的文件为准（`.trellis/.template-hashes.json`），没配的平台不生成 settings。
- skills：Trellis 的 `.claude/skills` 和 `.agents/skills` 内容不同，不能用符号链接。启用 Claude 时同步 agent-kit 的交付与治理技能。Codex 和 Droid 直接读 `.agents/skills`。
- 去重：不装 `task-start`、`decision`（由 Trellis 的任务、PRD、design.md 代替）；保留 `verify`（走真实用户路径）、`ship`（Trellis 到本地提交为止）、`retro`、`gc`（跨任务，Trellis 没有）。
- 项目级 spec 在 `.trellis/spec/project/` 维护跨模块职责、约束及验证入口。领域规则归对应层 spec。已有权威文档只加链接。一次任务的需求、验收、迁移计划留在 Trellis 任务。全局禁区留在 `.agent-kit/project-rules.md`。
- ruff 不检查 Trellis 自带的 Python 脚本；`scripts/risk` 把 `.trellis/tasks`、`workspace` 记为低风险，项目层 spec 记为高风险，其他层 spec 记为中风险，Trellis 流程文件记为高风险。
- `scripts/doctor` 会检查合并状态。以后 `trellis update` 覆盖掉 agent-kit 的 hook，或有人直接改了 AGENT-KIT 块，doctor 会报错，`scripts/setup` 能修复。CI 里（设置了 `CI` 环境变量）`scripts/setup` 只装依赖、不做这种修复，否则提交进来的不一致会在 CI 里被悄悄修好、查不出来。

几个值得一提的设计：
- **`scripts/risk`** 按路径和改动内容给 PR 定风险等级。按常见断言行净减少、新增 skip 和删除测试文件等线索提示可能的测试削弱，会有漏报和误报，CI 里没有 `allow-test-weakening` 标签就拦下。测试文件改名、挪目录按改名处理，不算删除；挪出测试目录才算削弱。`.agent-kit/risk-paths` 的规则行尾可以写注释。CI 运行的是**基线分支上的** risk 脚本和规则文件（workflow 文件本身仍来自 PR，改它要靠评审把关）。合并队列（`merge_group`）上 risk 作业直接给出通过结果，不会让必需检查卡住队列。
- **`scripts/doctor`** 检查这套协作配置本身：AGENTS.md 超长、引用了不存在的文件、skill 缺 frontmatter、CODEOWNERS 没覆盖规则文件、smoke 还没写，以及两类会偶发或只在某些机器上炸的 shell 写法（pipefail 下的 `| grep -q`；变量名后紧跟中文，macOS 自带的 bash 3.2 会把多字节字符读成变量名的一部分，`set -u` 下整个脚本挂掉）。它只检查 agent-kit 自己装的脚本，不管项目原有的 `scripts/` 文件。
- **`scripts/ralph`** 是有上限的 Ralph loop：每轮新会话，由 `scripts/verify` 判断完成与否（不信 agent 自己说完成）。连续两轮没有提交、或连续两轮同样的失败，就提前停止（判断「同样」时去掉测试耗时和临时路径；失败输出里没有 FAIL、error 之类的词时用最后几行比较）。`--agent claude` 的 Bash 白名单按项目生成：agent-kit 的脚本、git、答案文件里的 lint/测试/构建命令（可以加参数）、Trellis 的任务脚本、访问本机服务；还要别的用 `RALPH_CLAUDE_ALLOW` 追加。

## 自测

```sh
tests/selftest.sh
```

可单独运行 `tests/update.sh` 验证跨版本迁移、对齐记录和旧待办，或运行 `tests/audit.sh` 验证多人 Node 项目和单人自定义构建。演练只使用临时项目。

用模板生成真实项目（示例 todo CLI），验证下列行为：生成和初始化检查、故意改坏代码被 smoke 拦下（单元测试仍然是绿的）、风险判断和测试削弱识别、Stop hook、doctor 的各种损坏检测、ralph 的停止条件、pre-push 拦截、单人/多人/Node 模式生成、copier update 保留项目自己的改动；Trellis 模式下的合并结果、被覆盖后的检测和修复、SubagentStop hook、风险分级、升级 agent-kit 后 Trellis 块和项目说明都保留；已有项目接入时各类冲突文件的处理；doctor 发现偶发失败的 `| grep -q` 写法；doctor 发现变量名后紧跟中文的写法、发现 agent-kit 自己的脚本丢了可执行位、而不要求项目原有的 `scripts/` 文件可执行；Factory Droid：只配 Droid 的 Trellis 项目、Claude Code 和 Droid 同时配、不用 Trellis 时的 `.factory/settings.json`、Stop hook 在子目录触发、hook 丢失后 doctor 发现并由 setup 修复、已装 Trellis（只配 Droid）的项目接入；接入时的探测：pip + unittest + 固定旧版 ruff + GitLab 的项目（setup/check/verify 用项目自己的命令、不引入 uv 和 pytest，ADOPT.md 列出 CI 原样命令、校验和文件、ruff 排除项，按 GitLab 生成 CI 作业、CODEOWNERS、MR 模板并在根 `.gitlab-ci.yml` 末尾加 include，待人决定里有分支、ruff 排除，`--notes` 写进人补充的注意事项，没登记 Trellis 身份也能建任务），没有 lint 的项目不加 ruff、`-d` 覆盖探测结果，pnpm 项目用 package.json 已有的 scripts 并在 CI 装 pnpm；CI 里 `scripts/setup` 不修复生成文件、verify 能拦下；GitLab：生成的 CI 文件是合法 YAML、带 runner tags，CODEOWNERS 和风险规则覆盖 `.gitlab/`、`.gitlab-ci.yml`，doctor 发现根文件缺 include、检查生效的根目录 CODEOWNERS，在本地模拟 risk 作业（削弱测试没标签时失败、有标签放行、MR 改了 `scripts/risk` 也用目标分支的版本），Trellis + GitLab；已有 GitLab 项目根 CI 的几种写法（include 列表、`stages` 里没有 `test`、include 是单个字符串）；硬检查回归用例：测试文件改名不算削弱、挪出测试目录算，risk-paths 行尾注释，Stop hook 发现改坏的未跟踪文件（没有 md5sum 也行），pre-push 拒绝推送非 HEAD 和有未提交改动的情况，doctor 发现 copier 留下的冲突标记，按文档用 `copier update -d` 改命令，ralph 区分同样的和不同的失败、默认 claude 白名单含项目命令，adopt 失败后整体撤销、可以重跑，merge_group 上 risk 出结果；`scripts/kit`：工作区不干净、参数名写错、缺 `=` 时拒绝，一次改多个参数（含多行命令）不留冲突，`show` 不列内部字段，`upgrade` 保留 `set` 改过的命令和项目自己的改动；没装 Trellis 的项目接入时默认不用 Trellis，已装 Trellis 的自动组合、不重新安装，版本不同写进待人决定。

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

## 按批次交付

本地提交无需 PR/MR。交付时运行 `python3 scripts/review.py --plan origin/main`（换成实际目标）。默认 `adaptive` 低风险自查、中风险建议独立审核。`light` 低中风险按需审核。`strict` 要求 PR/MR 和独立审核。所有模式高风险都要独立审核、人工确认和 PR/MR。用 `scripts/kit set review_mode=strict` 等命令调整。单独审核的结果可以直接返回会话。

独立审核白名单在 `.agent-kit/review-exempt`，默认空。每行一个文件（如 `README.md`）或递归目录（如 `docs/examples/`），不支持通配符。只有整批变更全部匹配目标分支名单且未触及高风险或审核机制时才免独立审核和报告。严格模式仍需 PR/MR。验证、分支保护、推送授权和人工审批照常执行。

## 推送前审核

安装时按 INSTALL.md 扫描本机技能并询问用户。项目内运行 `python3 scripts/review.py --scan .` 可重新查看候选。在 `.agent-kit/project-rules.md` 写“审核技能：技能名”指定项目默认，当前任务可另行指定。未指定使用内置 `kit-review`。指定项缺失时重新选择。

需要审核时由 `ship` 发起独立只读审核，修复后复审。走 PR/MR 时附以下报告，未审核时省略整个审核段。CI 检查字段、源提交、目标分支和零阻塞通过结论。真实独立性需对照会话记录。GitLab 把报告放在描述前部，避免长描述截断，修改描述后新建流水线。

## 独立代码审核

- 提交：<完整源分支 SHA>
- 目标：<目标分支名>
- 审核者：<独立会话标识和模型>
- 技能：<实际使用的 skill>
- 检查范围：<目标 SHA、检查内容与方法>
- 发现与处置：<问题、位置和复审结果，或未发现>
- 剩余风险：<风险与未覆盖项，或无>
- 阻塞数：<未解决数量>
- 结论：<通过或未通过>
