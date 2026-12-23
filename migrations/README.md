# 发布时编写迁移清单

仅在发布改变了接入项目的行为、配置或规范时新增 `vX.Y.Z.json`。修复无需项目处理的问题可以只写 CHANGELOG。清单和筛选逻辑留在工具库，项目只带走适用事项。每个文件是一个 JSON 数组，例如

```json
[
  {
    "id": "owners",
    "type": "confirm",
    "when": { "team_mode": true, "vcs": ["github", "gitlab"] },
    "title": "核对规范负责人",
    "check": "检查 CODEOWNERS 和平台审批设置，记录验证结果或仍不可见的部分。"
  }
]
```

- ID 使用小写字母、数字和短横线，以字母开头。`policy` 留给程序生成的策略差异。发布后保持版本和 ID 不变，新要求另开事项。
- `auto` 说明工具已经执行的动作和如何复查，`confirm` 要求项目判断，`optional` 允许保留现状。清单中的文字不会被当作命令执行。
- `when` 可省略。按目标项目的 `team_mode`、`use_trellis`、`stack`、`vcs`、`review_mode` 匹配。各字段同时满足才适用，数组内命中一个即可。
- 版本按数值比较，起点不含、终点包含。首次接手旧待办沿用原起点，后续保留未验证项和已确认的依据。无法解析版本时提示人工核对。
- 在 `tests/update.sh` 中覆盖适用和不适用的项目、跨版本合并与验收，回归入口为 `tests/selftest.sh`。
