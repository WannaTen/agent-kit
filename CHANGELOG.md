# agent-kit 版本变化

## 未发布

- `gc` 新增架构演变与接手成本评估。`retro` 支持指定时间段，分析交付瓶颈、共性根因和治理效果。分析默认只读，定时任务如需写入教训请显式指定。

- 轻量模式和 Trellis 共用方案选择指引。先澄清目标与偏好，再跨领域比较三版方案、检验反例，验证和复盘时回看关键假设。

- 设计、实现和审核整改按风险推演连锁影响与维护成本。开发者先核实审核意见，再独立选择修法，有争议的阻塞项交独立复审。

- 安装时扫描并选择审核技能，默认 kit-review。推送前独立审核，PR/MR 描述附报告，CI 校验提交和结论。

- 精简开工指引和 skill 描述，按任务读取专项规范。Stop hook 和 Ralph 回传的长日志保留首尾，检查和 CI 照常执行。
- 新增 `.agent-kit/project-rules.md` 和 `scripts/kit rules`。接入和升级保留项目已有规则。多人模式自检会核对规则文件的所有者。
- 修正 CODEOWNERS 检查中 awk 的斜杠转义，拆分 GitLab CI 模板中超过 120 字符的注释。
- 项目规范默认只读。收尾先判断长期约束是否变化，`ship` 双向核对，`gc` 提出精简建议。仅修改规范时在 PR/MR 里单列「规范变更」。
- 轻量模式的架构文档和 Trellis 项目层规范提为高风险。多人项目升级后请按 [规范维护与审批](README.md#规范维护与审批) 补齐现有 CODEOWNERS，平台审批仍需另行启用。

- 任务分支可以分别指定合并目标。多分支项目用 `protected_branches` 配置 GitHub 和 GitLab 的直推检查，或用 `require_target=true` 单独开启目标确认。ship 遵循项目同步和合并规则。
- 新增 `scripts/kit status`、`target`。升级和改参数支持 `--dry-run`、`--diff`，先在临时副本检查冲突和定制删除。管理脚本及本地、CI 自检需要 Python 3。
- `.agent-kit/risk-paths.local` 和 `docs/agent-kit-setup.md` 由项目维护。旧规则保留在原文件，迁移时注意项目规则优先。doctor 增加必需脚本、技能、Stop 配置、规则、CI 入口和补丁残留检查。
- **从 v0.4.0 升级**请先读 [首次升级说明](README.md#从-v040-首次升级)。旧项目必须用新版模板入口预览，升级后核对分支范围、项目定制和接入记录。平台保护规则需要单独设置。

## v0.4.0

默认轻量接入，已有 Trellis 的项目自动组合。增加 agent 安装指引和 `scripts/kit show/set/upgrade`。
