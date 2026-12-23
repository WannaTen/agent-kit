# 定时 loop

以下 loop 按需启用，频率仅供参考。都通过 skill 执行，分析默认只出报告。需要写入记录或实施变更时在任务里明确说明，变更走项目的审核与 CI。

| loop | 频率 | 做什么 |
|---|---|---|
| retro | 每天一次 | 复盘返工和红灯，写 LESSONS.md，升级重复教训 |
| gc | 每周一次 | 清理重复、死代码、违规写法、文档漂移 |
| gc 可维护性评估 | 接手或重构前按需使用 | 模拟典型修改，判断保留、补强还是分阶段重构。需要追溯历史时用深度分析 |
| retro 交付效率 | 按月 | 分析近 30 天最慢的 PR/MR 和可避免等待 |
| retro 治理效果 | 措施上线并积累样本后 | 比较复发率、误报和维护成本 |
| triage（可选） | 每几小时 | 看新 issue：分类、复现、能修的开修复 PR，不能修的补充复现信息 |

## 怎么触发

在专门给 loop 用的 worktree 里跑（不要和手工开发共用 checkout）：

```sh
git worktree add ../<项目>-loops origin/<本次任务确认的目标分支>
```

**Claude Code 交互会话**（开着就一直跑）：

```
/loop 24h 使用 retro skill 复盘自上次以来的改动并记录到 LESSONS.md
```

**无人值守**（cron、Paseo 定时任务、GitHub Actions schedule 都可以），每次是一个新会话。提示里写明「无人值守」和授权范围，需要人决定时记录并停止：

```sh
claude -p "无人值守。使用 retro skill 复盘自上次以来的改动并记录到 LESSONS.md，升级以 PR 形式提交" --permission-mode acceptEdits
codex exec --full-auto "无人值守。按 .agents/skills/gc/SKILL.md 做一次清理，每类问题一个 PR"
droid exec --auto medium "无人值守。使用 gc skill 做一次清理，每类问题一个 PR"
```

无人值守的 loop 开出的 PR，和人开的一样走 `scripts/risk` 和 CI。多人项目里要给每个 loop 指定一位负责人，处理它开出的 PR。
