# 给 agent 的安装说明

人对你说「按这份文件给 <项目> 装 agent-kit」时，照下面做。这份文件所在的目录就是 agent-kit，下面记作 `$KIT`（用绝对路径）。

接入的目标是让项目获得经过验证的保护。按[质量体系建设指南](guides/quality.md)选择一条核心路径和一次典型修改，判断已有能力该保留、补强还是分阶段重构。指南留在工具库，日常开发按生成的 `AGENTS.md` 执行。

## 1. 先看清楚是哪种情况

在项目目录里看（目录不存在就是情况 A）：

| 情况 | 怎么判断 | 用什么装 |
|---|---|---|
| A. 新项目 | 目录不存在、是空的，或者只有 `.git`、README 这类还没有代码的文件 | `copier copy`（第 3 节） |
| B. 已有项目 | 是 git 仓库，里面已经有代码或配置 | `$KIT/adopt`（第 4 节） |
| C. 已经装过 | 有 `.agent-kit/copier-answers.yml` | 不要再装。改参数用 `scripts/kit set`，升级按下方「更新已有项目」。旧脚本可能忽略尾部的 --dry-run |
| D. 有代码但不是 git 仓库 | 有代码，没有 `.git` | 停下来问人：要不要先 `git init` 并把现有代码提交一次 |

### 更新已有项目

1. 先读 [README 的升级说明](README.md#参数和升级)和 [CHANGELOG](CHANGELOG.md)。核对项目版本、工作区和模板来源。本地工具可选，未安装时按 README 安装，或直接使用新版模板入口。不要在 v0.4.0 项目里调用旧脚本预览。
2. 有全局命令时，`agent-kit status --check` 查询上游，`agent-kit upgrade` 更新本机工具。用户只要求升级本机时到此为止。更新项目先用 `agent-kit update --diff --ref <本机版本>` 核对项目定制、审核和 CI 策略，再用相同标签执行 `agent-kit update --ref <本机版本>`。
3. 核对 `git status --short`、`git diff` 和新增文件，按项目要求运行 `scripts/doctor --strict`、`scripts/verify`。报告版本、验证结果和 `agent-kit status` 列出的工作流对齐待办。不要自动启动待办或切换当前任务。
4. 用户发起对齐时，沿用已有任务，按当前项目手册「升级后全盘审核」执行。用 `scripts/kit align` 核对各版本事项，`scripts/kit align audit` 盘点已提交的检查，另查未提交改动。先列依据、缺口和优先级，再按授权落地。沿同一用户路径复验正常、误改和恢复结果，未知事项保持开放。验收后用 `scripts/kit align complete "验收结果和证据位置"` 记录对齐版本，归档或清理待办，并提交 `.agent-kit/alignment.json`。

## 2. 安装参数一次问完

下面的都有默认值。人已经说了的不要再问；人说「你看着办」或者是无人值守运行，就全用默认值，并在报告里写明用了哪些默认值。

- **几个人开发**（`team_mode`，默认 `false`）。多人的话，还要负责人的 GitHub/GitLab 用户名（`owners`，例如 `@alice @org/core`）。
- **代码放在哪**（`vcs`，`github` 或 `gitlab`）。情况 B 不用问，adopt 会按 `.gitlab-ci.yml` 和远端地址判断。
- **新项目的技术栈**（`stack`：`python`、`node` 或 `other`）。情况 B 不用问，adopt 会按项目文件判断。
- **交付策略**（`review_mode`）。默认 `adaptive`，中风险建议独立审核。`light` 低中风险按需审核，`strict` 强制 PR/MR。所有模式高风险必须审核和 PR/MR。用 `-d review_mode=...` 传入。仅将用户指定的文件或目录逐行写进 `.agent-kit/review-exempt`，目录以 / 结尾，默认留空，保留已有名单。
- **合并约定**。若有多条开发线、轮换的开发分支或发布分支，核对仓库默认分支、直推跑检查的分支范围和每次任务如何确定目标。用 `-d default_branch=main -d "protected_branches=main dev_* release_*"` 等符合项目约定的值。仅知道目标不固定时用 `-d require_target=true`，不要自行猜目标。
- **用不用 Trellis**（`use_trellis`，默认 `false`）。只有人提到 Trellis，或者项目里已经有 `.trellis/` 时才相关；已经有的话 adopt 会自动组合，不用问。
- **用不用 Factory Droid**（`droid`）。情况 B 不用问，项目有 `.factory/` 时 adopt 会自动打开。

不要问检查命令。情况 B 由 adopt 按项目文件探测；情况 A 按技术栈生成默认命令，以后用 `scripts/kit set` 改。

**评估纯文档 CI**。先核对项目已有的触发条件、重复作业、文档用途和平台必需检查。保留已有名单，不从审核白名单推断 CI 豁免。确认不影响构建、发布和测试后才建议具体路径。只写入项目确认的 `.agent-kit/ci-exempt` 条目，默认空。按项目手册「纯文档分流」运行 `scripts/kit ci` 并演练。没有明确确认可以缺少整套检查时，不启用 `@native`。

只要求评估时不安装。用 `"$KIT/adopt" --assess <项目目录>` 定位 HEAD 的证据，结合指南只读分析。已接入项目可直接用 `gc` 做可维护性评估。

需要的工具：`copier`（没有就请人运行 `uv tool install copier`，或经人同意后你来装）、`git`、`python3`；Python 项目要 `uv`；Trellis 模式要 `node`（`npx`）。

### 确认独立审核技能

安装前运行 `python3 "$KIT/template/scripts/review.py" --scan <项目目录>`，核对当前客户端提供的技能列表和插件。只读候选元数据，排除无关项和重复镜像，不执行发现的技能。已有项目选择先展示并保留，升级不覆盖。

询问用户：“需要独立审核时会新开独立会话做 Code Review。可选通用 kit-review（默认）、以下本机候选，或自己指定技能名或路径。你想用哪个？”列出候选的来源和用途，没有候选也要提示可自行指定。用户已明确指定则直接核实。无人值守且未指定时沿用项目选择或默认技能，注明未经人工确认。

生成后在 `.agent-kit/project-rules.md` 用单行“审核技能：技能名”记录项目选择。优先用可移植的名称或项目相对路径，本机私有路径仅用于本次会话。指定项不可用或有歧义时先问，不能擅自回退。已有 PR/MR 模板保留原文并从项目手册补入报告段。

## 3. 情况 A：新项目

```sh
copier copy --trust --defaults -d project_name=<名字> -d stack=<python|node|other> [其他 -d 键=值] "$KIT" <项目目录>
cd <项目目录>
git init -b main                  # 按项目默认分支替换 main，已有 git 仓库跳过
# 先读 .agent-kit/project-rules.md（若存在），核对依赖安装与测试限制
# Python：uv init --package --name <名字> . && uv add --dev pytest
# Node：  npm init -y
scripts/setup
```

不加 `--vcs-ref` 时用 agent-kit 最新发布的版本（最新的 git 标签）；人要你用最新提交时加 `--vcs-ref HEAD`（adopt 是 `--ref HEAD`）。

然后按生成的 `docs/agent-kit.md`「初始化验收」做能在本地做的几项：

1. 有可用入口时写 `scripts/smoke`，断言用户可见结果，在隔离样例中验证典型误改会失败。第一条有副作用的路径还要核对失败后的状态。空项目将 smoke 和效果评估留到首个功能，在报告中标明待验证。
2. 写 `docs/architecture.md`（Trellis 模式在 `.trellis/spec/project/architecture.md`）。只记录长期的模块职责、依赖、数据归属和契约。实现步骤留给任务设计，开关与部署写在 README。还没有代码时只写打算怎么分模块，标明是计划。有明确边界后，按项目手册的「架构一致性」核对已有测试或 lint，用反例验证新检查。
3. `scripts/doctor`；能做到的话 `scripts/doctor --strict && scripts/verify`。
4. 填写第 6 节的项目接入报告。
5. 提交：`git add -A && git commit -m "接入 agent-kit"`。

## 4. 情况 B：已有项目

1. 工作区要干净。有未提交的改动时，不要自己 stash、提交或丢掉，问人怎么处理。
   如果这次要初始化 Trellis，先只读核对当前客户端、PATH 和项目已有平台。需要指定平台时向用户确认，例如 `-d "trellis_platforms=--codex --claude"`。这只选择生成哪些平台文件，不指定模型。已有 Trellis 不重新初始化。
2. 运行 `$KIT/adopt <项目目录> [-d 键=值 ...]`。它会从当前分支新建 `agent-kit-adopt` 分支，生成骨架并提交，写好接入任务 `.agent-kit/ADOPT.md`。失败时项目不会有任何改动，按报错修好原因后重跑。
3. **交给人看一眼，再开始接入任务。** 把 ADOPT.md 的「探测结果」和「待人决定」摘给人，问：有没有 agent 从代码里看不出来的禁区（按校验和发布的目录、有外部用户的接口、会碰真实设备或生产数据的命令）。人的回答写进「人补充的注意事项」并提交。无人值守运行时跳过这一步，在报告里写明没有经人确认。
4. 先读项目规则。组合模式在派发前执行 `.agent-kit/ADOPT.md` 的「Trellis 角色分工」。在实际使用环境只读探查并展示客户端、可确认的模型、已有配置和派发能力，再询问规划、开发、检查、调研各用哪个 Code Agent 和模型。已有明确选择不重复问，无人值守保留现状。这里的检查与第 2 节的独立审核分开选择。
5. 按 `.agent-kit/ADOPT.md` 对照接入前提交评估原有检查，必要时补强。依据历史和反例判断是否需要重构，超出接入范围的工作分阶段安排，保留原有有效保障。按「完成标准」验收，遇到冲突时向人确认。

## 5. 不要做的事

- 不要推送、不要开 PR/MR、不要改 GitHub/GitLab 上的设置，除非人明确要你做。分支保护、必需检查、`allow-test-weakening` 标签这些平台设置列在 `docs/agent-kit.md` 里，交给人。
- 不要为了让检查通过去删测试、放宽断言、批量格式化或批量修改业务代码。
- 不要手改 `.agent-kit/copier-answers.yml`，改参数用 `scripts/kit set`。
- 不要改 `$KIT` 里的任何文件。

## 6. 完成后报告

如果模板提供 `.agent-kit/project-rules.md`，把确认过的项目约束合并进去，保留已有规则。专项规范只链接原文。用 `scripts/kit rules` 核对并在报告中指出规则文件。

在项目里运行 `scripts/kit status`（旧版本没有该命令时直接检查生成文件），填写并提交 `docs/agent-kit-setup.md`。保留原有记录，填完移除「（待填写）」。列出接入前提交、按用途分组的增删改、原配置去向、业务代码与测试是否变化、团队日常能获得的具体帮助。用 `git diff --stat <接入前提交>` 和 `git status --short` 核对。分开写明配置存在、已实际验证、仍需人工处理的项目。不要复制密钥、含凭据的 URL 或完整私有日志。

给人的回复链接到报告，再概括以下内容。

- 是哪种情况，用了哪些参数（哪些是人给的，哪些是默认值）。
- `scripts/doctor --strict` 和 `scripts/verify` 的结果（贴最后几行）。没有通过的，原因是什么。
- smoke 走的是哪条路径，故意改坏时是哪一步拦下的；还没写 smoke 的话说明原因。
- 用哪次典型改动评估了项目，哪些能力有效、哪些仍会漏检。给出优先建议、证据和复测方式。有结构性问题时，说明各阶段的验收、回退和退出条件。
- 还要人做的事：「待人决定」里没解决的、平台设置、`doctor` 的警告。
