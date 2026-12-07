# 项目层规范（agent-kit）

这一层由 agent-kit 维护，Trellis 的 `trellis update` 不会覆盖。所有任务都适用，建任务时请把需要的文件加进 `implement.jsonl` / `check.jsonl`。

| 文件 | 内容 | 什么时候读 |
|---|---|---|
| [architecture.md](./architecture.md) | 模块、依赖方向、数据归属、对外契约、核心用户路径 | 改代码前；改了边界要同步更新 |
| [code-standards.md](./code-standards.md) | 硬规则（从 LESSONS.md 升级来的） | 实现和检查时 |
| [verification.md](./verification.md) | 怎样验证、怎样算合格 | trellis-check 和收尾时 |

## Quality Check

- 运行 `scripts/check`，必须通过。提交前在 HEAD 上运行 `scripts/verify`，必须通过。
- 按 [verification.md](./verification.md) 走一遍任务 `prd.md` 里的用户可见结果。
- 对照 [code-standards.md](./code-standards.md) 逐条检查本次 diff。
- 不删除、跳过或放宽已有测试来变绿。
