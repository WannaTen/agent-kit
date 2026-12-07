# 验证

"测试通过"不等于"功能能用"。trellis-check 和收尾时都按这里验证。详细步骤见 `verify` skill。

1. `scripts/check` 通过（快检查：格式、lint、类型、测试）。trellis-check 子 agent 结束时，hook 会再跑一次，不过会被打回。
2. 提交前 `scripts/verify` 在 HEAD 上通过（全量：doctor + 构建 + 全部测试 + smoke）。
3. 用用户真正会用的入口（CLI / HTTP / 页面）走一遍 `prd.md` 里的每条用户可见结果，记录看到了什么。
4. 至少走一条失败路径（错误输入、重复操作、重启、旧数据）。
5. 新加的测试或检查：故意改坏实现，确认它会失败，再改回来。
6. 报告只写真正跑过的命令和结果，带 commit SHA；没验证的写明原因。
