# 项目层规范（agent-kit）

这一层由 agent-kit 维护，Trellis 的 `trellis update` 不会覆盖。所有任务都适用，建任务时请把需要的文件加进 `implement.jsonl` / `check.jsonl`。

| 文件 | 内容 | 什么时候读 |
|---|---|---|
| [architecture.md](./architecture.md) | 模块、依赖方向、数据归属、对外契约、核心用户路径 | 改代码前；改了边界要同步更新 |
| [code-standards.md](./code-standards.md) | 硬规则（从 LESSONS.md 升级来的） | 实现和检查时 |
| [verification.md](./verification.md) | 怎样验证、怎样算合格 | trellis-check 和收尾时 |

## 维护规范

Trellis 3.3 要求做一次判断。按 `AGENTS.md` 的「规范维护」决定是否写入。没有新的长期约束、纠错证据或复盘结论时，在收尾回复里说明理由即可。

- 架构只保留跨任务的职责和约束。例如新增一个可选检查，回调顺序留在任务设计，开关默认值写在使用说明。只有控制权发生变化时，才在「数据和状态归属」修订谁能做决定。
- 发生跨层契约变化时，在对应层的 spec 维护可验证的签名、边界行为和测试要求。已有权威契约就引用，避免在架构文档重复维护字段或错误矩阵。
- 发现实现和规则不一致，先核对原决策和测试。若无法确认哪个应改，交给负责人判断。

## Quality Check

- 运行 `scripts/check`，必须通过。提交前在 HEAD 上运行 `scripts/verify`，必须通过。
- 按 [verification.md](./verification.md) 走一遍任务 `prd.md` 里的用户可见结果。
- 对照 [code-standards.md](./code-standards.md) 逐条检查本次 diff。
- 不删除、跳过或放宽已有测试来变绿。
