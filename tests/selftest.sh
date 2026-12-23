#!/usr/bin/env bash
# agent-kit 自测：用模板生成项目，验证每个机制在该拦的时候拦、该放的时候放。
# 用法：tests/selftest.sh   （需要 copier、uv、git）
set -uo pipefail
kit=$(cd "$(dirname "$0")/.." && pwd)
fx=$kit/tests/fixture-python
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
export GIT_AUTHOR_NAME=selftest GIT_AUTHOR_EMAIL=selftest@example.invalid GIT_COMMITTER_NAME=selftest GIT_COMMITTER_EMAIL=selftest@example.invalid
unset CI
# 生成失败时禁止在上一个目录继续执行测试里的 git 和文件操作。
enter_test_dir() { cd "$@" || exit 1; }

pass=0; failn=0
ok()   { echo "  ✓ $*"; pass=$((pass+1)); }
bad()  { echo "  ✗ $*"; failn=$((failn+1)); }
expect_ok()   { local d=$1; shift; if "$@" >"$work/out" 2>&1; then ok "$d"; else bad "$d"; tail -15 "$work/out" | sed 's/^/      /'; fi; }
expect_fail() { local d=$1; shift; if "$@" >"$work/out" 2>&1; then bad "${d}（本应失败却通过了）"; tail -15 "$work/out" | sed 's/^/      /'; else ok "$d"; fi; }
expect_out()  { local d=$1 pat=$2; if grep -qE "$pat" "$work/out"; then ok "$d"; else bad "${d}（输出里没有 /$pat/）"; tail -15 "$work/out" | sed 's/^/      /'; fi; }

gen() { # gen <目录> <copier 参数...>
  local dst=$1; shift
  copier copy --trust --vcs-ref HEAD --defaults -q "$@" "$kit" "$dst" >/dev/null 2>"$work/copier.err" || { cat "$work/copier.err"; return 1; }
}

check_governance() {
  python3 - "$1" <<'PY3'
from pathlib import Path
import sys
gc, retro = [Path(f'.agents/skills/{name}/SKILL.md').read_text() for name in ('gc', 'retro')]
for skill in (gc, retro):
    assert '分析默认只读' in skill
assert all(term in gc for term in ('历史演变', '接手评估', '移除候选', '回退办法'))
assert all(term in retro for term in ('交付效率', '逐页取全', '共性根因', '治理效果', '复发率'))
assert ('GitLab API' in retro) == (sys.argv[1] == 'gitlab')
assert ('GitHub API' in retro) == (sys.argv[1] == 'github')
trellis = Path('.agent-kit/AGENTS.kit.md').exists()
assert ('docs/decisions/' in gc) != trellis
assert ('.trellis/tasks/archive/' in retro) == trellis
manual = Path('docs/agent-kit.md').read_text()
assert '## 架构一致性' in manual and '新增违规必须失败' in manual
assert '用同一反例复验' in manual and 'scripts/kit align audit' in manual
assert 'scripts/kit align audit' in gc and 'scripts/kit align audit' in retro
assert '同一反例改进前后' in Path('.agents/skills/ship/SKILL.md').read_text()
if 'stack: python' in Path('.agent-kit/copier-answers.yml').read_text().splitlines():
    assert 'Python CLI 保存失败' in manual and 'Node 项目给共享配置' not in manual
assert '架构越界' in retro
skills = Path('.agents/skills')
assert '架构检查' in (skills / 'verify/SKILL.md').read_text()
assert '逐项比较新旧依赖' in (skills / 'kit-review/SKILL.md').read_text()
kb = '.trellis/spec/project' if trellis else 'docs'
assert f'{kb}/architecture.md' in (skills / 'ship/SKILL.md').read_text()
assert all(t in gc for t in ('可维护性评估', '修改和影响', '验证和回退', '分阶段重构', '退出条件'))
assert '分阶段重构' in retro and '质量基线' in Path('docs/agent-kit-setup.md').read_text()
assert not Path('guides/quality.md').exists()
assert ('现有 Trellis 任务' in gc) == trellis
if trellis:
    assert not Path('docs/code-standards.md').exists()
    index = Path(kb, 'index.md').read_text()
    assert '## Pre-Development Checklist' in index and '## Quality Check' in index
    link = '../../../.agents/skills/verify/SKILL.md'
    assert link in Path(kb, 'verification.md').read_text()
    assert Path(kb, link).samefile(skills / 'verify/SKILL.md')
PY3
}

python_app() { # 在生成的项目里放入示例 todo CLI
  ( cd "$1" && git init -q -b main && uv init -q --package --name todo . >/dev/null 2>&1 && uv add -q --dev pytest >/dev/null 2>&1
    cp "$fx/app.py" src/todo/__init__.py; mkdir -p tests; cp "$fx/test_todo.py" tests/; cp "$fx/smoke" scripts/smoke
    for a in docs/architecture.md .trellis/spec/project/architecture.md; do [ -f "$a" ] && sed -i '/AGENT_KIT_TODO/d' "$a"; done
    uvx ruff format -q src tests ; scripts/setup >/dev/null 2>&1; git add -A; git commit -qm init )
}

echo "== 1. 生成：多人模式，Python"
expect_ok "接入前只读探查按提交取证，不执行项目，也不把线索当结论" python3 "$kit/tests/assessment.py"
expect_ok "迁移清单、版本范围和降级保护" python3 "$kit/tests/migrations.py"
P=$work/team; expect_ok "copier 生成" gen "$P" -d project_name=todo -d stack=python -d use_trellis=false -d team_mode=true -d "owners=@alice @bob"
enter_test_dir "$P"
expect_ok "  交付策略、白名单和基线报告校验" python3 -B "$kit/tests/delivery.py" "$P"
expect_ok "  github 治理分析模式与平台、任务来源匹配" check_governance github
expect_ok "未初始化完成时，普通 doctor 只警告" scripts/doctor
expect_fail "未初始化完成时，doctor --strict 失败" scripts/doctor --strict
expect_out "  指出 smoke 没写" "smoke 还没写"
[ -L .claude/skills ] && ok ".claude/skills 是指向 .agents/skills 的链接" || bad ".claude/skills 不是链接"
[ -f .agent-kit/copier-answers.yml ] && ok "记录了 copier 答案（可升级）" || bad "缺 copier 答案文件"

echo "== 2. 完成初始化后全量验证通过"
python_app "$P"
expect_ok "scripts/verify 通过" scripts/verify
expect_ok "GitHub 原生过滤、轻量验证、全量回退和撤销" uv run -q --no-project --with pyyaml python -B "$kit/tests/ci_scope.py" "$P"

echo "== 3. 故意改坏：单测仍绿，smoke 要拦下"
sed -i 's/save(args.db, items)/save(args.db, [])/' src/todo/__init__.py
expect_ok "  单元测试仍然通过（它们没覆盖存储）" uv run pytest -q
expect_fail "  scripts/verify 被 smoke 拦下" scripts/verify
expect_out "  失败信息指向缺失的数据" "list 缺少第一项"
git checkout -q -- .
sed -i '/except ValueError as e:/a\            save(args.db, [])' src/todo/__init__.py
expect_ok "  失败分支丢失数据，原有单测仍绿" uv run pytest -q
expect_fail "  错误提示正确但数据损坏，补强后的 smoke 拦截" scripts/verify
expect_out "  由失败后的状态断言拦截" "失败后原有数据被改变"
git restore src/todo/__init__.py
expect_ok "  恢复后原数据和重试结果正确" scripts/smoke

# 只测固定样例中的模板开销，不给用户的项目内容加长度门槛。
check_entry_rules() {
  python3 - "$1" <<'PY3'
from pathlib import Path
import sys
entry = Path(sys.argv[1]).read_text()
rules = Path('.agent-kit/project-rules.md').read_text()
assert len(entry) + len(rules) <= 1500, (len(entry), len(rules))
assert '只读问答' in entry and 'scripts/verify' in entry and 'scripts/risk' in entry
assert '先独立核实' in entry
kb = Path('docs' if sys.argv[1] == 'AGENTS.md' else '.trellis/spec/project')
standards = (kb / 'code-standards.md').read_text()
assert '二阶影响' in standards and '三阶影响' in standards and '回退办法' in standards
assert '最小复杂度' in standards and '旧路径' in standards
skills = Path('.agents/skills')
guide = Path('.agent-kit/planning.md')
assert str(guide) in entry and 'Ask User' in entry
plan = guide.read_text()
assert all(term in plan for term in ('Ask User', '推荐项', '等回答', '重新判断分析深度', '不减少验证'))
assert all(term in plan for term in ('症状与根因', '用户偏好', '其他领域', '三版', '最强反对意见', '重新评估'))
if kb == Path('docs'):
    assert 'trellis-brainstorm' not in plan
    for name in ('task-start', 'decision'):
        assert str(guide) in (skills / name / 'SKILL.md').read_text()
else:
    assert 'trellis-brainstorm' in entry and str(guide) in (kb / 'index.md').read_text()
    assert all(term in plan for term in ('prd.md', 'design.md', 'implement.md', '批准最新摘要'))
assert '长期维护成本' in (skills / 'kit-review/SKILL.md').read_text()
ship = (skills / 'ship/SKILL.md').read_text()
assert '先核实' in ship and '不能自行撤销阻塞' in ship
assert 'scripts/kit upgrade' not in entry and 'docs/agent-kit-setup.md' not in entry
PY3
}
expect_ok "  轻量模式入口精简且包含方案选择、验证和审核规则" check_entry_rules AGENTS.md
echo "== 4. scripts/risk"
rules=.agent-kit/project-rules.md
grep -Fq "$rules" AGENTS.md && grep -Fq "$rules" .agents/skills/task-start/SKILL.md && grep -Fq "$rules" .agents/skills/ship/SKILL.md \
  && ok "  轻量模式开工和交付都引用项目规则" || bad "  缺少项目规则入口"
echo '集成测试只用临时数据库' >> "$rules"
scripts/risk --base main >"$work/out" 2>&1
expect_out "  单独修改项目规则触发高风险" '高风险路径：.agent-kit/project-rules.md'
echo 'high data/*' >> .agent-kit/risk-paths.local
( cd docs && ../scripts/kit rules ) >"$work/out" 2>&1 && grep -Fq '集成测试只用临时数据库' "$work/out" \
  && grep -Fq 'high data/*' "$work/out" && grep -Fq 'docs/code-standards.md' "$work/out" \
  && ok "  子目录里也能查看规则、风险路径和来源" || { bad "  kit rules 输出不完整"; cat "$work/out"; }
git restore "$rules" .agent-kit/risk-paths.local
mv .agent-kit/planning.md "$work/planning.md"
expect_fail "  缺少方案选择指引时自检失败" scripts/doctor
expect_out "  指出缺少方案选择指引" '缺少 .agent-kit/planning.md'
mv "$work/planning.md" .agent-kit/planning.md
mv "$rules" "$work/rules.md"
expect_fail "  缺少项目规则时自检失败" scripts/doctor
expect_fail "  缺少项目规则时 rules 返回失败" scripts/kit rules
mv "$work/rules.md" "$rules"
echo '<<<<<<< before updating' >> "$rules"
expect_fail "  项目规则残留冲突标记时自检失败" scripts/doctor
git restore "$rules"
sed -i '\#^/.agent-kit/ #d' .github/CODEOWNERS
expect_fail "  项目规则缺少所有者时失败" scripts/doctor
expect_out "  指出项目规则的具体路径" '没有覆盖 /.agent-kit/project-rules.md'
echo '/.agent-kit/project-rules.md @bob' >> .github/CODEOWNERS
expect_ok "  支持单独给项目规则指定负责人" scripts/doctor --strict
git restore .github/CODEOWNERS
grep -Fq 'sub(/[^\/]+$/, "", dir)' scripts/doctor && ok "  awk 字符类转义斜杠" || bad "  awk 中未转义斜杠"
grep -q '项目规范默认只读' AGENTS.md && grep -q '仅当规范有改动' .agents/skills/ship/SKILL.md && grep -q '规范冗余' .agents/skills/gc/SKILL.md \
  && ok "  轻量模式开工、交付、清理都有规范边界" || bad "  轻量模式缺少规范维护提示"
echo '新增职责' >>docs/architecture.md
scripts/risk --base main >"$work/out" 2>&1; expect_out "  轻量模式架构变更高风险" "高风险路径：docs/architecture.md"
git restore docs/architecture.md
git checkout -q -b weaken
sed -i '/assert items ==/d' tests/test_todo.py; git commit -qam "删一条断言"
expect_ok "  普通模式只报告" scripts/risk --base main
expect_out "  判为高风险：断言净减少" "高.*|断言净减少"
expect_fail "  --enforce 无标签时拦下" scripts/risk --base main --enforce
PR_LABELS="bug,allow-test-weakening" expect_ok "  有 allow-test-weakening 标签时放行" env PR_LABELS="bug,allow-test-weakening" scripts/risk --base main --enforce
git checkout -q main; git checkout -q -b skipit
sed -i 's/^def test_add_rejects_empty/@pytest.mark.skip\ndef test_add_rejects_empty/' tests/test_todo.py; git commit -qam "skip 一个测试"
scripts/risk --base main >"$work/out" 2>&1; expect_out "  新增 skip 被识别" "新增了 1 处 skip"
git checkout -q main; git checkout -q -b rules
echo "# x" >> scripts/check; git commit -qam "改检查脚本"
scripts/risk --base main >"$work/out" 2>&1; expect_out "  改判定脚本判为高风险" "改动风险：高"
git checkout -q main; git checkout -q -b smoke-add
sed -i 's/^echo "smoke 通过"/uv run todo --db "$db" list | grep -q "写周报"\necho "smoke 通过"/' scripts/smoke; git commit -qam "smoke 加检查"
scripts/risk --base main >"$work/out" 2>&1; expect_out "  给 smoke 加检查不算高风险" "改动风险：低"
git checkout -q main; git checkout -q -b smoke-weaken
sed -i '/写周报" <<<"\$list"/d' scripts/smoke; git commit -qam "smoke 删检查"
scripts/risk --base main >"$work/out" 2>&1; expect_out "  删 smoke 的检查算削弱测试" "scripts/smoke 的断言净减少"
git checkout -q main; git checkout -q -b feature
sed -i 's/return items + \[{"text": text, "done": False}\]/return [*items, {"text": text, "done": False}]/' src/todo/__init__.py
printf '\n\n' >> tests/test_todo.py; echo 'def test_add_keeps_order():
    assert [i["text"] for i in add(add([], "a"), "b")] == ["a", "b"]' >> tests/test_todo.py
git commit -qam "普通改动"
scripts/risk --base main >"$work/out" 2>&1; expect_out "  代码+测试的小改动判为低风险" "改动风险：低"
sed -i 's/@pytest.mark.skip//' tests/test_todo.py
git checkout -q -f main; git checkout -q -b mvtest
mkdir -p tests/unit; git mv tests/test_todo.py tests/unit/test_todo.py; git commit -qm "挪测试目录"
expect_ok "  测试文件挪目录（改名）不算削弱测试" scripts/risk --base main --enforce
git checkout -q main; git checkout -q -b mvout
git mv tests/test_todo.py todo_cases.py; git commit -qm "挪出测试目录"
expect_fail "  测试文件挪出测试目录算削弱测试" scripts/risk --base main --enforce
expect_out "  指出挪到了哪里" "移到了测试目录之外（todo_cases.py）"
git checkout -q main; git checkout -q -b rulecomment
printf '# 注释行\nhigh src/todo/*   # 核心逻辑，行尾注释\n' > "$work/rules"
sed -i 's/text = text.strip()/text = text.strip()  # 去空白/' src/todo/__init__.py; git commit -qam "改核心逻辑"
AGENT_KIT_RISK_RULES="$work/rules" scripts/risk --base main >"$work/out" 2>&1
expect_out "  risk-paths 的规则行尾带注释也生效" "高风险路径：src/todo/__init__.py（规则 src/todo/\*）"
git checkout -q main

echo "== 5. Claude Code Stop hook"
H=.claude/hooks/stop-check.sh
expect_ok "  主干上无改动：放行" bash -c "echo '{\"stop_hook_active\":false}' | $H"
git checkout -q -b hooktest
echo "x = 1  " >> src/todo/__init__.py   # ruff format 会不通过
echo '{"stop_hook_active":false}' | $H >"$work/out" 2>&1; rc=$?
[ $rc -eq 2 ] && ok "  有改动且 check 失败：exit 2 拦住 agent" || bad "  期望 exit 2，实际 $rc"
expect_out "  把失败原因喂回给 agent" "scripts/check 没有通过"
expect_ok "  stop_hook_active=true 时放行（防死循环）" bash -c "echo '{\"stop_hook_active\": true}' | $H"
git checkout -q -- .
printf '\n\n'  >> tests/test_todo.py; echo 'def test_more():
    assert add([], "c")[0]["done"] is False' >> tests/test_todo.py
git commit -qam "提交后再停" 
expect_ok "  改动已提交且 check 通过：放行" bash -c "echo '{}' | $H"
# 没有 md5sum 的机器（macOS 默认）上也要正常工作：放一个会失败的 md5sum 在 PATH 最前面
mkdir -p "$work/nomd5"; printf '#!/bin/sh\nexit 127\n' > "$work/nomd5/md5sum"; chmod +x "$work/nomd5/md5sum"
printf 'X = 1\n' > src/todo/extra.py
expect_ok "  新建的未跟踪文件 check 通过：放行" env PATH="$work/nomd5:$PATH" bash -c "echo '{}' | $H"
printf 'X = 1  \n' > src/todo/extra.py
echo '{}' | PATH="$work/nomd5:$PATH" $H >"$work/out" 2>&1; rc=$?
[ $rc -eq 2 ] && ok "  改坏还没 git add 的新文件：重新检查并拦下（没有 md5sum 也一样）" || bad "  未跟踪文件改坏后被缓存放行（exit $rc）"
rm src/todo/extra.py
cat > scripts/check <<'NOISY'
#!/usr/bin/env bash
printf 'START-%10000s-END\n' ' '
exit 1
NOISY
echo '{}' | "$H" >"$work/out" 2>&1; rc=$?
[ "$rc" = 2 ] && grep -q START "$work/out" && grep -q END "$work/out" && [ "$(wc -c < "$work/out")" -lt 4500 ] \
  && ok "  Stop 失败长行保留首尾，仍拦截" || bad "  Stop 反馈截断错误"
git restore scripts/check
git checkout -q main

echo "== 6. doctor 能发现 harness 自身的损坏"
cp AGENTS.md "$work/AGENTS.bak"
awk 'BEGIN {for (i=0; i<101; i++) print "填充"}' >> AGENTS.md
expect_fail "  AGENTS.md 超过 100 行" scripts/doctor; cp "$work/AGENTS.bak" AGENTS.md
echo '见 `docs/不存在.md`' >> AGENTS.md
expect_fail "  AGENTS.md 引用了不存在的文件" scripts/doctor; cp "$work/AGENTS.bak" AGENTS.md
sed -i '/^description:/d' .agents/skills/gc/SKILL.md
expect_fail "  skill 缺 description" scripts/doctor; git checkout -q -- .agents
sed -i 's|^/docs/architecture.md .*|/docs/architecture.md # 暂无负责人|' .github/CODEOWNERS
expect_fail "  架构条目没有实际负责人时拒绝" scripts/doctor
expect_out "  指出缺少架构负责人" '没有覆盖 /docs/architecture.md'
git restore .github/CODEOWNERS
sed -i '\#^/scripts/#d' .github/CODEOWNERS
expect_fail "  CODEOWNERS 没覆盖 scripts/" scripts/doctor; git checkout -q -- .github
rm .claude/skills; mkdir .claude/skills
expect_fail "  .claude/skills 不是链接" scripts/doctor; rmdir .claude/skills; ln -s ../.agents/skills .claude/skills
chmod -x scripts/check
expect_fail "  agent-kit 自己的脚本丢了可执行位" scripts/doctor
expect_out "  指出是哪个脚本" "scripts/check 不可执行"
chmod +x scripts/check
printf 'echo "$db（已清理）"\n' >> scripts/smoke
expect_fail "  脚本里变量名后紧跟中文（macOS bash 3.2 下会挂）" scripts/doctor
expect_out "  指出行号和改法" "scripts/smoke:[0-9]+ 变量名后紧跟中文"
git checkout -q -- scripts/smoke
echo 'curl -s http://x | grep -q y' >> scripts/smoke
expect_fail "  smoke 在 pipefail 下用 '| grep -q'（偶发失败写法）" scripts/doctor
expect_out "  指出行号和改法" "scripts/smoke:[0-9]+ 在 pipefail 下"
git checkout -q -- scripts/smoke
printf '<<<<<<< before updating\nuv run pytest -q\n=======\nuv run pytest -q -x\n>>>>>>> after updating\n' >> scripts/verify
expect_fail "  copier update 留下的冲突标记：doctor 发现" scripts/doctor
expect_out "  指出是哪个文件" "未解决的合并冲突.*scripts/verify"
git checkout -q -- scripts/verify
expect_ok "  恢复后通过" scripts/doctor --strict

echo "== 7. scripts/ralph（用假 agent 测循环控制）"
git checkout -q -b ralph-ok
sed -i 's/text = text.strip()/text = text/' src/todo/__init__.py; git commit -qam "引入 bug"
mkdir -p tasks; echo "修复 add 不去除首尾空白的问题，scripts/verify 通过即完成" > tasks/strip.md; git add tasks; git commit -qm task
cat > "$work/fixer.sh" <<'F'
cat >/dev/null
sed -i 's/text = text$/text = text.strip()/' src/todo/__init__.py
git commit -qam "fix: 去除首尾空白"
sed -i 's/STATUS: continue/STATUS: complete/' .agent-kit/ralph/strip.progress.md
F
RALPH_AGENT_CMD="bash $work/fixer.sh" scripts/ralph tasks/strip.md --rounds 3 >"$work/out" 2>&1; rc=$?
[ $rc -eq 0 ] && ok "  修好 + verify 通过 + complete → 成功结束" || { bad "  期望 0，实际 $rc"; tail "$work/out"; }
git checkout -q main; git checkout -q -b ralph-lazy
sed -i 's/text = text.strip()/text = text/' src/todo/__init__.py; git commit -qam "引入 bug"
mkdir -p tasks; echo "同上" > tasks/strip.md; git add tasks; git commit -qm task
RALPH_AGENT_CMD="cat >/dev/null" scripts/ralph tasks/strip.md --rounds 5 >"$work/out" 2>&1; rc=$?
[ $rc -eq 4 ] && ok "  agent 没有进展 → 提前停止（不耗满轮数）" || { bad "  期望 4，实际 $rc"; tail "$work/out"; }
cat > "$work/liar.sh" <<'F'
cat >/dev/null
echo "# 无关改动 $RANDOM" >> README.md; git commit -qam "无关改动"
sed -i 's/STATUS: continue/STATUS: complete/' .agent-kit/ralph/strip.progress.md
F
RALPH_AGENT_CMD="bash $work/liar.sh" scripts/ralph tasks/strip.md --rounds 2 >"$work/out" 2>&1; rc=$?
[ $rc -ne 0 ] && ok "  agent 谎报 complete 但 verify 失败 → 不算完成" || bad "  谎报 complete 被当成完成"
cat > "$work/busy.sh" <<'F'
cat >/dev/null
echo "# 无关改动 $RANDOM" >> README.md; git commit -qam "无关改动"
F
RALPH_AGENT_CMD="bash $work/busy.sh" scripts/ralph tasks/strip.md --rounds 4 >"$work/out" 2>&1; rc=$?
[ $rc -eq 4 ] && grep -q "连续 2 轮同样的失败" "$work/out" && ok "  每轮都有提交但失败一样（测试耗时不同）→ 判为同样的失败并停止" || { bad "  期望同样的失败停止，实际 $rc"; tail -5 "$work/out"; }
git checkout -q -f main; git checkout -q -b ralph-steps
mkdir -p tasks; echo "分步完成" > tasks/steps.md; git add tasks; git commit -qm task
cat > "$work/stepper.sh" <<'F'
cat >/dev/null
n=$(( $(cat .agent-kit/ralph/n 2>/dev/null || echo 0) + 1 )); echo "$n" > .agent-kit/ralph/n
printf '#!/usr/bin/env bash\necho "第 %s 步还没做完" >&2\nexit 1\n' "$n" > scripts/smoke; git add -A; git commit -qm "第 $n 步"
F
RALPH_AGENT_CMD="bash $work/stepper.sh" scripts/ralph tasks/steps.md --rounds 3 >"$work/out" 2>&1; rc=$?
[ $rc -eq 3 ] && ! grep -q "同样的失败" "$work/out" && ok "  失败输出里没有英文关键词、但每轮不同 → 不误判为同样的失败" || { bad "  期望跑满 3 轮（exit 3），实际 $rc"; tail -5 "$work/out"; }
git checkout -q -f main

git checkout -q -b ralph-output
mkdir -p tasks; echo "限制回传日志" > tasks/large.md
cat > scripts/verify <<'NOISY'
#!/usr/bin/env bash
printf 'START-%10000s-END\n' ' '
exit 1
NOISY
git add tasks scripts/verify; git commit -qm "模拟超长单行"
RALPH_AGENT_CMD="cat >'$work/last-prompt'" scripts/ralph tasks/large.md --rounds 2 >"$work/out" 2>&1; rc=$?
[ "$rc" != 0 ] && grep -q START "$work/last-prompt" && grep -q END "$work/last-prompt" && [ "$(wc -c < "$work/last-prompt")" -lt 6500 ] \
  && ok "  Ralph 下一轮只收到失败长行首尾" || bad "  Ralph 回传内容异常"
git checkout -q main
echo "== 8. pre-push hook 拦住坏代码"
git init -q --bare "$work/remote.git"; git remote add origin "$work/remote.git"
expect_ok "  好代码可以 push" git push -q origin main
git checkout -q -b badpush; echo "x=1  " >> src/todo/__init__.py; git commit -qam bad
expect_fail "  坏代码 push 被拦下" git push -q origin badpush
git checkout -q -f main
expect_fail "  推送的不是当前 HEAD（工作区代表不了它）：拒绝" git push -q origin badpush:refs/heads/other
expect_out "  说明原因" "不是当前 HEAD"
git tag t-bad badpush
expect_ok "  推送标签不跑检查" git push -q origin t-bad
echo "# 未提交" >> src/todo/__init__.py
expect_fail "  已跟踪文件有未提交的改动：拒绝" git push -q origin main
expect_out "  说明原因" "未提交的改动"
git checkout -q -- .; echo scratch > scratch.txt
expect_ok "  只有未跟踪文件：提醒后照常检查" git push -q origin main
expect_out "  提醒有未跟踪文件" "有未跟踪的文件"
rm scratch.txt

echo "== 9. 单人模式和 Node 栈也能生成"
S=$work/solo; expect_ok "  单人模式生成" gen "$S" -d project_name=solo -d stack=python -d use_trellis=false -d team_mode=false
[ ! -e "$S/.github/CODEOWNERS" ] && ok "  单人模式没有 CODEOWNERS" || bad "  单人模式不应有 CODEOWNERS"
( cd "$S" && git init -q && scripts/doctor ) >"$work/out" 2>&1 && ok "  单人模式 doctor 通过" || { bad "  单人模式 doctor"; cat "$work/out"; }
N=$work/node; expect_ok "  Node 栈生成" gen "$N" -d "protected_branches=main dev_* release/*" -d project_name=web -d stack=node -d use_trellis=false -d team_mode=false
grep -Fq 'branches: ["main", "dev_*", "release/*"]' "$N/.github/workflows/agent-kit.yml" && grep -q "npm test" "$N/scripts/verify" && grep -q "setup-node" "$N/.github/workflows/agent-kit.yml" && ok "  Node 栈命令和 CI 正确" || bad "  Node 栈渲染不对"
uv run -q --no-project --with pyyaml python - "$P/.github/workflows/agent-kit.yml" "$N/.github/workflows/agent-kit.yml" "$P/.agent-kit/copier-answers.yml" <<'PY' >"$work/out" 2>&1 && ok "  CI workflow 和答案文件是合法 YAML" || { bad "  YAML 不合法"; cat "$work/out"; }
import sys, yaml
for f in sys.argv[1:]:
    yaml.safe_load(open(f))
PY
uv run -q --no-project --with pyyaml python - "$P/.github/workflows/agent-kit.yml" <<'PY' >"$work/out" 2>&1 && ok "  risk 作业在 merge_group 上也给出结果（合并队列不会卡住）" || { bad "  risk 在 merge_group 上不出结果"; cat "$work/out"; }
import sys, yaml
risk = yaml.safe_load(open(sys.argv[1]))["jobs"]["risk"]
assert "merge_group" in risk["if"] and "pull_request" in risk["if"]
assert any("merge_group" in s.get("if", "") and "run" in s for s in risk["steps"])
assert all("pull_request" in s.get("if", "") for s in risk["steps"] if "merge_group" not in s.get("if", ""))
PY
TB=$work/trunk; expect_ok "  主干不叫 main：生成" gen "$TB" -d project_name=t -d stack=python -d use_trellis=false -d default_branch=trunk
grep -q 'kit target --base' "$TB/.claude/hooks/stop-check.sh" && grep -q trunk "$TB/.agent-kit/branches.json" && ok "  Stop hook 用答案里的主干名" || bad "  Stop hook 写死了 main"
Q=$work/quote; expect_ok "  命令里带引号和 \$：生成" gen "$Q" -d project_name=q -d stack=other -d use_trellis=false -d 'test_cmd=pytest -k "not slow" --basetemp=$HOME/x'
( cd "$Q" && git init -q -b main && bash -n scripts/ralph && git add -A && git commit -qm init && mkdir -p tasks && echo t > tasks/t.md && git add tasks && git commit -qm t ) >"$work/out" 2>&1 || { bad "  ralph 语法或准备失败"; cat "$work/out"; }
mkdir -p "$work/fakebin"; printf '#!/usr/bin/env bash\ncat >/dev/null\nprintf "%%s\\n" "$@" > "$FAKE_ARGS"\n' > "$work/fakebin/claude"; chmod +x "$work/fakebin/claude"
( cd "$Q" && PATH="$work/fakebin:$PATH" FAKE_ARGS="$work/args" RALPH_CLAUDE_ALLOW='Bash(make test:*)' scripts/ralph tasks/t.md --rounds 1 ) >/dev/null 2>&1
grep -qxF 'Bash(pytest -k "not slow" --basetemp=$HOME/x:*)' "$work/args" && grep -qxF 'Bash(scripts/*)' "$work/args" && grep -qxF 'Bash(make test:*)' "$work/args" && grep -qxF -- '--allowedTools' "$work/args" \
  && ok "  ralph 默认的 claude 命令：白名单含项目的测试命令（引号、\$ 原样）和 RALPH_CLAUDE_ALLOW" || { bad "  claude 参数不对"; cat "$work/args"; }

echo "== 10. 模板升级（copier update）保留项目自己的改动"
K2=$work/kit2; git clone -q "$kit" "$K2"; ( cd "$K2" && git checkout -q -B main HEAD && git tag -l | xargs -r git tag -d >/dev/null && git rm -rq . )
# 用 kit 的工作区内容（含未提交的改动），和 gen 用的模板一致
( cd "$kit" && git ls-files -co --exclude-standard -z | xargs -0 tar -cf - ) | tar -C "$K2" -xf -
( cd "$K2" && git add -A && { git diff --cached --quiet || git commit -qm "工作区"; } )
U=$work/upd
copier copy --trust --vcs-ref HEAD --defaults -q -d project_name=upd -d stack=python -d use_trellis=false -d team_mode=false "$K2" "$U" >/dev/null 2>&1
python_app "$U" >/dev/null 2>&1
printf '# 自有约束\n禁止修改外部数据。\n' > "$U/.agent-kit/project-rules.md"
cp "$U/.agent-kit/project-rules.md" "$work/owned-rules"
( cd "$U" && echo "- 本项目规则：金额一律用整数分" >> docs/code-standards.md && git commit -qam "项目自己的规则" )
( cd "$K2" && sed -i 's/^## 本项目$/9. **模板新增的通用规则（升级测试用）。**\n\n## 本项目/' template/_partials/code-standards.md.jinja && echo '模板新增的示例内容' >> template/.agent-kit/project-rules.md && git commit -qam "模板加规则" )
( cd "$U" && scripts/kit upgrade --ref HEAD ) >"$work/out" 2>&1
grep -q "模板新增的通用规则" "$U/docs/code-standards.md" && ok "  模板的新规则同步进来了" || { bad "  模板改动没同步"; tail "$work/out"; }
grep -q "金额一律用整数分" "$U/docs/code-standards.md" && ok "  项目自己加的规则保留了" || bad "  项目自己的规则丢了"
grep -q "smoke 通过" "$U/scripts/smoke" && ok "  项目自己写的 smoke 保留了" || bad "  smoke 被覆盖"
grep -q "核对 git diff" "$work/out" && ok "  scripts/kit upgrade 跑完给出下一步" || { bad "  kit upgrade 输出不对"; tail "$work/out"; }
enter_test_dir "$U"
expect_fail "  scripts/kit set：工作区不干净时拒绝" scripts/kit set build_cmd=-
expect_out "  说明要先提交" "先提交"
git add -A && git commit -qm "升级"
expect_fail "  scripts/kit set：不认识的参数拒绝" scripts/kit set test_cdm=pytest
expect_out "  列出可以改的参数" "可以改的有.*test_cmd"
expect_fail "  scripts/kit set：没有 = 拒绝" scripts/kit set test_cmd
expect_ok "  scripts/kit set 改多行命令" scripts/kit set "test_cmd=$(printf '%s\n' 'uv run pytest -q' 'uv run pytest -q --co')" default_branch=trunk
grep -qx 'uv run pytest -q --co' scripts/verify && grep -q 'uv run pytest -q --co' .agent-kit/copier-answers.yml && ! grep -q '^<<<<<<<' scripts/verify \
  && grep -q '^default_branch: trunk' .agent-kit/copier-answers.yml && grep -q 'trunk' .agent-kit/branches.json \
  && ok "  脚本和答案文件都更新，没有冲突，一次改了两个参数" || { bad "  scripts/kit set 没生效"; tail "$work/out"; grep -n pytest scripts/verify; }
git add -A && git commit -qm "改命令"
scripts/kit show >"$work/out" 2>&1; expect_out "  scripts/kit show 列出当前答案" "^default_branch: trunk"
! grep -q '^_' "$work/out" && ok "  show 不列内部字段" || bad "  show 列出了 _src_path 等内部字段"
sed -i 's/^- 本项目规则：金额一律用整数分$/- 本项目规则：金额一律用整数分（手改）/' docs/code-standards.md; git commit -qam "项目改规则"
( cd "$K2" && sed -i 's/模板新增的通用规则（升级测试用）/模板新增的通用规则（第二版）/' template/_partials/code-standards.md.jinja && git commit -qam "模板再改" )
expect_ok "  scripts/kit upgrade 升到第二版" scripts/kit upgrade
grep -q "第二版" docs/code-standards.md && grep -q "（手改）" docs/code-standards.md && grep -qx 'uv run pytest -q --co' scripts/verify \
  && ok "  升级保留了 kit set 改的命令和项目自己的改动" || { bad "  升级后内容不对"; tail "$work/out"; }
expect_ok "  升级后 doctor 通过" scripts/doctor
expect_ok "  改参和两次升级后项目专属规则逐字节保留" cmp "$work/owned-rules" .agent-kit/project-rules.md
enter_test_dir "$kit"

echo "== 11. Trellis 组合模式"
T=$work/trellis
expect_ok "  生成（含 trellis init）" gen "$T" -d project_name=todo -d stack=python -d use_trellis=true -d team_mode=true -d "owners=@alice @bob"
enter_test_dir "$T"
expect_ok "  github 治理分析模式与平台、任务来源匹配" check_governance github
grep -q "<!-- TRELLIS:START -->" AGENTS.md && grep -q "<!-- AGENT-KIT:START -->" AGENTS.md && grep -q "## 本项目特有的注意事项" AGENTS.md \
  && ok "  AGENTS.md 同时有 Trellis 块、AGENT-KIT 块和项目说明" || bad "  AGENTS.md 合并不对"
python3 - <<'PY2' && ok "  settings.json 同时有 Trellis 和 agent-kit 的 hooks" || bad "  settings.json 合并不对"
import json; h=json.load(open(".claude/settings.json"))["hooks"]
assert "SessionStart" in h and "UserPromptSubmit" in h
assert any("stop-check.sh" in x["command"] for e in h["Stop"] for x in e["hooks"])
assert any(e.get("matcher")=="trellis-check" for e in h["SubagentStop"])
PY2
[ ! -L .claude/skills ] && [ -f .claude/skills/retro/SKILL.md ] && [ -f .claude/skills/trellis-check/SKILL.md ] && [ -f .agents/skills/retro/SKILL.md ] \
  && ok "  agent-kit 和 Trellis 的 skills 在两处都有" || bad "  skills 分布不对"
[ ! -e .agents/skills/task-start ] && [ ! -e .agents/skills/decision ] && [ ! -e docs/architecture.md ] && [ -f .trellis/spec/project/architecture.md ] \
  && ok "  去掉了和 Trellis 重复的 task-start、decision，知识放在 .trellis/spec/project/" || bad "  去重不对"
grep -q "/.trellis/workflow.md @alice @bob" .github/CODEOWNERS && ok "  CODEOWNERS 覆盖 Trellis 流程文件" || bad "  CODEOWNERS 没覆盖 Trellis"
expect_fail "  初始化未完成时 doctor --strict 失败" scripts/doctor --strict
python_app "$T"
git status --short .trellis .claude .codex .factory | grep -q . && bad "  python_app 改动了 Trellis 文件" || ok "  没有改动 Trellis 自带的文件"
expect_ok "  scripts/verify 通过（ruff 不检查 Trellis 自带脚本）" scripts/verify
grep -q "无需更新是常态" AGENTS.md && grep -q '收尾回复' .trellis/spec/project/index.md && grep -q '规范变更' .claude/skills/ship/SKILL.md \
  && ok "  Trellis 3.3 允许无需更新，ship 按需说明" || bad "  Trellis 规范判断指引不完整"
for name in architecture code-standards index verification; do
  spec=.trellis/spec/project/$name.md
  echo '变更规范' >>"$spec"
  scripts/risk --base HEAD >"$work/out" 2>&1
  expect_out "  项目层 $name 属于高风险" "高风险路径：$spec"
  git restore "$spec"
  sed -i "\#^/$spec #d" .github/CODEOWNERS
  expect_fail "  缺少 $name 负责人" scripts/doctor
  expect_out "  明确指出 $name 路径" "没有覆盖 /$spec"
  git restore .github/CODEOWNERS
done
sed -i '\#^/.trellis/spec/project/#d' .github/CODEOWNERS
echo '/.trellis/spec/project/ @alice' >> .github/CODEOWNERS
expect_ok "  接受项目规范目录统一负责人" scripts/doctor --strict
git restore .github/CODEOWNERS
expect_ok "  Trellis 入口精简且方案选择接入原有规划流程" check_entry_rules .agent-kit/AGENTS.kit.md
expect_ok "  Trellis 自己的任务脚本可用" python3 .trellis/scripts/task.py list

# 模拟 trellis update 覆盖了 settings.json，丢掉 agent-kit 的 hook
python3 -c "import json;d=json.load(open('.claude/settings.json'));d['hooks'].pop('Stop');json.dump(d,open('.claude/settings.json','w'))"
expect_fail "  settings.json 丢了 agent-kit 的 hook：doctor 发现" scripts/doctor
expect_out "  指出缺的是 Stop hook" "缺少 agent-kit 的 Stop hook"
expect_ok "  scripts/setup 修复" scripts/setup
expect_ok "  修复后 doctor 通过" scripts/doctor --strict
# 有人直接改了 AGENT-KIT 块，项目说明写在末尾
sed -i 's/^- 不为了变绿而删除/- 可以为了变绿删除/' AGENTS.md; echo "- 测试数据在 tests/data，不要提交大文件" >> AGENTS.md
expect_fail "  AGENT-KIT 块被直接改动：doctor 发现" scripts/doctor
expect_fail "  CI 里 scripts/setup 不修复生成文件，verify 能拦下" env CI=true bash -c 'scripts/setup && scripts/verify'
grep -q "^- 可以为了变绿删除" AGENTS.md && ok "  CI 的 setup 没改 AGENTS.md" || bad "  CI 的 setup 改了 AGENTS.md"
scripts/sync-agent-config >/dev/null
grep -q "^- 不为了变绿而删除" AGENTS.md && grep -q "测试数据在 tests/data" AGENTS.md && grep -q "<!-- TRELLIS:START -->" AGENTS.md \
  && ok "  sync 恢复 AGENT-KIT 块，保留 Trellis 块和项目说明" || bad "  sync 结果不对"
git add -A; git commit -qm "项目说明"

echo '{"stop_hook_active":false,"hook_event_name":"SubagentStop","agent_type":"trellis-check"}' > "$work/sub.json"
git checkout -q -b sub; echo "x = 1  " >> src/todo/__init__.py
.claude/hooks/stop-check.sh < "$work/sub.json" >"$work/out" 2>&1; rc=$?
[ $rc -eq 2 ] && ok "  trellis-check 子 agent 留下不过的代码：SubagentStop hook 打回" || bad "  SubagentStop 期望 exit 2，实际 $rc"
git checkout -q -- .; git checkout -q main

git checkout -q -b r1; mkdir -p .trellis/tasks/x; echo '{}' > .trellis/tasks/x/task.json; git add -A; git commit -qm t
scripts/risk --base main >"$work/out" 2>&1; expect_out "  只改 Trellis 任务记录：低风险" "改动风险：低"
git checkout -q main; git checkout -q -b r2; echo "# x" >> .trellis/workflow.md; git commit -qam w
scripts/risk --base main >"$work/out" 2>&1; expect_out "  改 Trellis 流程文件：高风险" "改动风险：高"
git checkout -q main; git checkout -q -b r3; echo "- 新约定" >> .trellis/spec/backend/error-handling.md; git commit -qam s
scripts/risk --base main >"$work/out" 2>&1; expect_out "  trellis-update-spec 补充 spec：中风险" "改动风险：中"
git checkout -q main
grep -qF '"Bash(python3 .trellis/scripts/*)"' scripts/ralph && bash -n scripts/ralph && ok "  ralph 的 claude 白名单含 Trellis 的任务脚本" || bad "  ralph 没放行 Trellis 脚本"

echo "== 12. Trellis 模式下升级 agent-kit"
K3=$work/kit3; git clone -q "$kit" "$K3"; ( cd "$K3" && git checkout -q -B main HEAD )
V=$work/tupd
copier copy --trust --vcs-ref HEAD --defaults -q -d project_name=tupd -d stack=python -d use_trellis=true -d team_mode=false "$K3" "$V" >/dev/null 2>&1
python_app "$V" >/dev/null 2>&1
( cd "$V" && echo "- 本项目：金额一律用整数分" >> AGENTS.md && git commit -qam "项目说明" )
( cd "$K3" && sed -i 's/^## 完成的定义$/## 完成的定义\n\n- （升级测试）模板新增的完成条件。/' template/_partials/agents-body.md.jinja && git commit -qam "模板改动" )
( cd "$V" && copier update -a .agent-kit/copier-answers.yml --trust --defaults --vcs-ref HEAD -q ) >"$work/out" 2>&1
grep -q "模板新增的完成条件" "$V/AGENTS.md" && ok "  模板改动同步进 AGENT-KIT 块" || { bad "  AGENT-KIT 块没更新"; tail "$work/out"; }
grep -q "<!-- TRELLIS:START -->" "$V/AGENTS.md" && grep -q "金额一律用整数分" "$V/AGENTS.md" && ok "  Trellis 块和项目说明都保留" || bad "  升级丢了内容"
( cd "$V" && scripts/doctor --strict ) >"$work/out" 2>&1 && ok "  升级后 doctor 通过" || { bad "  升级后 doctor 失败"; cat "$work/out"; }
enter_test_dir "$kit"

echo "== 13. 已有项目接入（adopt）"
E=$work/existing; mkdir -p "$E" && enter_test_dir "$E" && git init -q -b main
cp "$fx/app.py" app.py
printf '# 已有项目\n\n- 只用标准库\n' > AGENTS.md
printf '# 规则\n\n- 提交前跑测试\n' > CLAUDE.md
mkdir -p .claude scripts .github/workflows .agent-kit
echo '本仓库只用标准库' > .agent-kit/project-rules.md
printf '{"permissions":{"allow":["Bash(make test)"]},"hooks":{"PostToolUse":[{"matcher":"Edit","hooks":[{"type":"command","command":"echo edited"}]}]}}' > .claude/settings.json
printf 'name: tests\non: [push]\njobs: {}\n' > .github/workflows/ci.yml
printf 'echo 项目自己的检查\n' > scripts/check; chmod +x scripts/check
printf '#!/usr/bin/env python3\nprint(1)\n' > scripts/util.py   # 项目自己的脚本，故意不可执行
printf 'secret.env\n' > .gitignore
git add -A; git commit -qm "已有项目"
echo "dirty" > dirty.txt
expect_fail "  工作区不干净时拒绝接入" "$kit/adopt" "$E" --ref HEAD
rm dirty.txt
mkdir "$work/cli"
printf '#!/bin/sh\ntouch "%s/cli-started"\n' "$work" > "$work/cli/codex"
chmod +x "$work/cli/codex"
expect_ok "  adopt 完成（-d use_trellis=true）" env PATH="$work/cli:$PATH" "$kit/adopt" "$E" --ref HEAD -d use_trellis=true
expect_out "  CLI 只作候选提示" "当前 PATH.*未验证.*codex"
[ ! -e "$work/cli-started" ] && ! grep -q '当前 PATH' .agent-kit/ADOPT.md \
  && ok "  不启动 CLI，不写入本机探测结果" || bad "  CLI 探查有副作用"
python3 - <<'PY' && ok "  接入任务先探查，再询问并按角色配置" || bad "  Trellis 分工指引不完整"
from pathlib import Path
task = Path('.agent-kit/ADOPT.md').read_text()
guide = task.split('## Trellis 角色分工', 1)[1].split('## 独立审核', 1)[0]
assert guide.index('只读探查') < guide.index('展示后询问') < guide.index('按确认结果落实')
assert all(key in guide for key in ('trellis-brainstorm', 'trellis-implement', 'trellis-check', 'trellis-research',
                                   '.codex/agents/', '.claude/agents/', '.factory/droids/', 'inline', '无人值守', '未实测'))
PY
[ "$(git branch --show-current)" = agent-kit-adopt ] && ok "  在新分支 agent-kit-adopt 上" || bad "  分支不对"
grep -q "secret.env" .gitignore && grep -q ".agent-kit/ralph" .gitignore && ok "  .gitignore 保留原内容并补上条目" || bad "  .gitignore 不对"
head -1 CLAUDE.md | grep -q "@AGENTS.md" && grep -q "提交前跑测试" CLAUDE.md && ok "  CLAUDE.md 保留原内容，开头导入 AGENTS.md" || bad "  CLAUDE.md 不对"
grep -q "<!-- TRELLIS:START -->" AGENTS.md && grep -q "<!-- AGENT-KIT:START -->" AGENTS.md && grep -q "原有的项目说明" AGENTS.md && grep -q "只用标准库" AGENTS.md \
  && ok "  原 AGENTS.md 并进「原有的项目说明（待整理）」" || bad "  AGENTS.md 合并不对"
python3 - <<'PY2' && ok "  settings.json：原权限和 hook + Trellis + agent-kit 的 hooks" || bad "  settings.json 合并不对"
import json; d=json.load(open(".claude/settings.json")); h=d["hooks"]
assert "Bash(make test)" in d["permissions"]["allow"]
assert "PostToolUse" in h and "SessionStart" in h and "Stop" in h and "SubagentStop" in h
PY2
[ -f .github/workflows/ci.yml ] && [ -f .github/workflows/agent-kit.yml ] && ok "  原 CI 保留，agent-kit 的 CI 另起文件" || bad "  CI 文件不对"
grep -q "项目自己的检查" .agent-kit/legacy/scripts/check && grep -q "harness 自检" scripts/check && ok "  同名的 scripts/check 移到 legacy，等接入任务处理" || bad "  scripts/check 处理不对"
grep -q "legacy/scripts/check" .agent-kit/ADOPT.md && ok "  ADOPT.md 列出了待处理的 legacy 文件" || bad "  ADOPT.md 没列 legacy"
ls .trellis/tasks | grep -q adopt-agent-kit && ok "  建了 Trellis 接入任务" || bad "  没建 Trellis 任务"
git diff --quiet main -- .agent-kit/project-rules.md && grep -Fq '.agent-kit/project-rules.md' .agent-kit/ADOPT.md \
  && ok "  adopt 保留已有规则，接入任务提示合并约束" || bad "  adopt 处理规则失败"
scripts/kit rules >"$work/out" 2>&1 && grep -q '本仓库只用标准库' "$work/out" && grep -q '.trellis/spec/project/index.md' "$work/out" \
  && grep -Fq '.agent-kit/project-rules.md' .trellis/spec/project/index.md && grep -Fq '.agent-kit/project-rules.md' AGENTS.md \
  && ok "  Trellis 规则入口和专项规范路径正确" || bad "  Trellis 缺规则入口"
task_dir=$(ls -d .trellis/tasks/*-adopt-agent-kit | head -1)
for phase in implement check; do
  expect_ok "  Trellis $phase 可加入项目规则" python3 .trellis/scripts/task.py add-context "$task_dir" "$phase" .agent-kit/project-rules.md '项目约束'
  grep -Fq '.agent-kit/project-rules.md' "$task_dir/$phase.jsonl" && ok "  $phase 清单包含规则" || bad "  $phase 清单缺少规则"
done
git restore "$task_dir"/{implement,check}.jsonl
git diff --quiet main -- app.py && ok "  没碰业务代码" || bad "  改动了业务代码"
[ ! -x scripts/util.py ] && ok "  没给项目自己的 scripts/util.py 加可执行位" || bad "  改了项目文件的权限"
scripts/doctor >"$work/out" 2>&1; grep -q "util.py" "$work/out" && bad "  doctor 要求项目自己的 scripts 文件可执行" || ok "  doctor 不管项目自己的 scripts 文件"
[ -z "$(git status --porcelain)" ] && ok "  骨架已提交，工作区干净" || bad "  有未提交的文件"
expect_fail "  已接入的项目再跑 adopt 会拒绝" "$kit/adopt" "$E" --ref HEAD
git grep -q '/agent-kit-adopt-' HEAD && bad "  提交里留下了临时 worktree 的路径" || ok "  提交里没有临时 worktree 的路径"
enter_test_dir "$kit"

F=$work/existing-badjson; mkdir -p "$F/.claude" && enter_test_dir "$F" && git init -q -b main
cp "$fx/app.py" app.py; printf '{\n  // 带注释的 JSON\n  "permissions": {}\n}\n' > .claude/settings.json
git add -A; git commit -qm "已有项目"; before=$(git rev-parse HEAD)
expect_fail "  原 settings.json 不是合法 JSON：adopt 失败" "$kit/adopt" "$F" --ref HEAD
expect_out "  说明是哪个文件" "settings.json 不是合法的 JSON"
[ "$(git branch --show-current)" = main ] && [ "$(git rev-parse HEAD)" = "$before" ] && [ -z "$(git status --porcelain --ignored)" ] \
  && ! git rev-parse -q --verify agent-kit-adopt >/dev/null && [ "$(git worktree list | wc -l)" -eq 1 ] && grep -q '带注释' .claude/settings.json \
  && ok "  失败后整体撤销：分支、worktree、文件都和接入前一样" || { bad "  失败后留下了残局"; git status --short --ignored; git branch; git worktree list; }
printf '{"permissions": {}}\n' > .claude/settings.json; git commit -qam "修好 JSON"
expect_ok "  修好后可以直接重跑" "$kit/adopt" "$F" --ref HEAD
if grep -q 'Trellis 角色分工' "$work/out" .agent-kit/ADOPT.md; then bad "  轻量模式误问 Trellis 分工"; else ok "  轻量模式跳过角色选择"; fi
grep -q '^use_trellis: false' .agent-kit/copier-answers.yml && [ ! -e .trellis ] && [ -L .claude/skills ] && ok "  没装 Trellis 的项目默认不用 Trellis" || bad "  默认模式不对"
[ -x scripts/kit ] && ok "  scripts/kit 可执行" || bad "  scripts/kit 不可执行"
enter_test_dir "$kit"
I=$work/existing-ignored; mkdir -p "$I/scripts" && enter_test_dir "$I" && git init -q -b main
cp "$fx/app.py" app.py; printf 'scripts/check\n' > .gitignore; echo 'echo 本地检查' > scripts/check
git add -A; git commit -qm "已有项目"
expect_fail "  和 agent-kit 同名的文件被 git 忽略：先停下" "$kit/adopt" "$I" --ref HEAD -d use_trellis=false
expect_out "  列出是哪个文件" "没有被 git 跟踪.*scripts/check"
grep -q '本地检查' scripts/check && ! git rev-parse -q --verify agent-kit-adopt >/dev/null && ok "  被忽略的文件原样保留，没建分支" || bad "  被忽略的文件被改动或建了分支"
enter_test_dir "$kit"

echo "== 13b. 已有项目的架构一致性"
boundary=$work/boundary
mkdir -p "$boundary/tests" "$boundary/docs" "$boundary/scripts"
enter_test_dir "$boundary"
git init -q -b main
echo "CLI 经 service 访问 storage，旧入口 cli_legacy.py 暂时除外。" > docs/architecture.md
echo "项目约定：入口只展示结果" > docs/code-standards.md
echo 'def read(): return "ready"' > storage.py
printf 'import storage\ndef status(): return storage.read()\n' > service.py
printf 'import service\nprint(service.status())\n' > cli.py
printf 'import storage as db\nprint(db.read())\n' > cli_legacy.py
printf '#!/bin/sh\nset -eu\ntest "$(python3 cli.py)" = ready\n' > scripts/smoke
chmod +x scripts/smoke
cp "$fx/architecture.py" tests/test_architecture.py
git add -A && git commit -qm "现有依赖约束和一项例外"
expect_ok "  接入含架构测试的项目" "$kit/adopt" "$boundary" --ref HEAD -d install_cmd=-
git diff --quiet main -- docs/code-standards.md && grep -q '分阶段重构' .agent-kit/ADOPT.md \
  && ok "  原样保留项目规范，接入任务要求判断保障是否有效" || bad "  规范被替换或缺少处置要求"
grep -q '架构规范与检查候选.*docs/architecture.md.*tests/test_architecture.py' .agent-kit/ADOPT.md \
  && git diff --quiet main -- docs/architecture.md tests/test_architecture.py \
  && ok "  提示并保留原有架构约束" || bad "  架构线索遗漏或原文件被改写"
expect_ok "  已确认的旧入口仍可用" scripts/verify
# 架构测试检查依赖关系，原 smoke 只覆盖新入口。先证明漏检，再保护迁移期间的旧用户。
sed -i 's/print(db.read())/print("wrong")/' cli_legacy.py
expect_ok "  反例：旧入口已坏，原有架构测试和 smoke 仍绿" scripts/verify
echo 'test "$(python3 cli_legacy.py)" = ready || { echo "旧入口结果不兼容"; exit 1; }' >> scripts/smoke
expect_fail "  补强原有 smoke 后能发现同一缺陷" scripts/verify
expect_out "  由旧入口断言拦截" "旧入口结果不兼容"
git restore cli_legacy.py
expect_ok "  迁移前两个入口都能正常使用" scripts/verify
git commit -qm "先保护旧入口" -- scripts/smoke
printf 'from storage import read\nprint(read())\n' > cli.py
expect_ok "  绕过服务层时功能仍正常" scripts/smoke
expect_fail "  快检查拦截新增依赖" scripts/check
expect_out "  指出越界" "新增越界依赖.*cli.py.*storage"
git show main:cli.py > cli_legacy.py
expect_fail "  违规总数没变，CI 的 verify 仍拦截" env CI=true scripts/verify
expect_out "  不允许新入口替换存量例外" "新增越界依赖"
git show main:cli.py > cli.py
expect_fail "  修复存量时要求清除失效例外" scripts/verify
expect_out "  提示收紧例外" "移除已失效的例外"
sed -i 's/^EXCEPTIONS = .*/EXCEPTIONS = set()/' tests/test_architecture.py
expect_ok "  清除失效例外后复验通过" scripts/verify
git restore cli_legacy.py tests/test_architecture.py
expect_ok "  回退迁移仍保留两入口的行为保护" scripts/verify
grep -q '旧入口结果不兼容' scripts/smoke && ok "  回退未丢失补强的检查" || bad "  回退丢失检查"
enter_test_dir "$kit"

echo "== 14. Factory Droid"
DR=$work/droid
expect_ok "  Trellis 模式只配 Droid：生成" gen "$DR" -d project_name=todo -d stack=python -d use_trellis=true -d droid=true -d trellis_platforms=--droid -d team_mode=true -d "owners=@alice"
enter_test_dir "$DR"
python3 - <<'PY2' && ok "  .factory/settings.json：Trellis 的 hooks + agent-kit 的 Stop hook，没有 SubagentStop" || bad "  .factory/settings.json 合并不对"
import json; h=json.load(open(".factory/settings.json"))["hooks"]
assert "SessionStart" in h
assert any("stop-check.sh" in x["command"] for e in h["Stop"] for x in e["hooks"])
assert not any("stop-check.sh" in x["command"] for e in h.get("SubagentStop", []) for x in e["hooks"])
PY2
[ ! -e .claude/settings.json ] && [ ! -e .claude/skills ] && ok "  没配 Claude Code 时不生成 .claude/settings.json 和 .claude/skills" || bad "  不该有 .claude 的 settings/skills"
grep -q "^/.factory/ @alice" .github/CODEOWNERS && ok "  CODEOWNERS 覆盖 .factory/" || bad "  CODEOWNERS 没覆盖 .factory/"
python_app "$DR"
git status --short .trellis .factory | grep -q . && bad "  python_app 改动了 Trellis 文件" || ok "  没有改动 Trellis 自带的文件"
expect_ok "  scripts/verify 通过（ruff 不检查 .factory）" scripts/verify
cmd=$(python3 -c "import json;print(next(x['command'] for e in json.load(open('.factory/settings.json'))['hooks']['Stop'] for x in e['hooks'] if 'stop-check' in x['command']))")
git checkout -q -b droidhook; echo "x = 1  " >> src/todo/__init__.py
( cd src && echo '{"hook_event_name":"Stop","stop_hook_active":false,"cwd":"x"}' | CLAUDE_PROJECT_DIR=$PWD FACTORY_PROJECT_DIR=$PWD sh -c "$cmd" ) >"$work/out" 2>&1; rc=$?
[ $rc -eq 2 ] && ok "  Droid 的 Stop hook 在子目录里触发也能找到脚本，check 不过时 exit 2" || { bad "  期望 exit 2，实际 $rc"; tail -5 "$work/out"; }
expect_out "  把失败原因喂回给 agent" "scripts/check 没有通过"
git checkout -q -- .; git checkout -q main
python3 -c "import json;d=json.load(open('.factory/settings.json'));d['hooks'].pop('Stop');json.dump(d,open('.factory/settings.json','w'))"
expect_fail "  .factory/settings.json 丢了 Stop hook：doctor 发现" scripts/doctor
expect_out "  指出缺的是 Droid 的 Stop hook" "factory/settings.json 缺少 agent-kit 的 Stop hook"
expect_ok "  scripts/setup 修复" scripts/setup
expect_ok "  修复后 doctor 通过" scripts/doctor --strict
git checkout -q -b r4; echo '{}' > .factory/x.json; git add -A; git commit -qm f
scripts/risk --base main >"$work/out" 2>&1; expect_out "  改 .factory：高风险" "改动风险：高"
git checkout -q main

DB=$work/droid-both
expect_ok "  Trellis 模式 droid=true：默认平台带上 --droid" gen "$DB" -d project_name=todo -d stack=python -d use_trellis=true -d droid=true -d team_mode=false
python3 - "$DB" <<'PY2' && ok "  Claude Code 和 Droid 两边都有 agent-kit 的 hook" || bad "  两个平台的 hook 不全"
import json, sys, os; os.chdir(sys.argv[1])
c=json.load(open(".claude/settings.json"))["hooks"]; f=json.load(open(".factory/settings.json"))["hooks"]
assert any("stop-check.sh" in x["command"] for e in c["Stop"] for x in e["hooks"]) and "SubagentStop" in c
assert any("stop-check.sh" in x["command"] for e in f["Stop"] for x in e["hooks"])
PY2
grep -q -- "--droid" "$DB/.agent-kit/copier-answers.yml" && ok "  答案里记下了 --droid" || bad "  trellis_platforms 没带 --droid"

DN=$work/droid-solo
expect_ok "  不用 Trellis、droid=true：生成" gen "$DN" -d project_name=solo -d stack=python -d use_trellis=false -d droid=true -d team_mode=false
grep -q 'stop-check.sh' "$DN/.factory/settings.json" 2>/dev/null && ok "  生成了 .factory/settings.json 的 Stop hook" || bad "  缺 .factory/settings.json"
( cd "$DN" && git init -q && scripts/doctor ) >"$work/out" 2>&1 && ok "  doctor 通过" || { bad "  doctor 失败"; cat "$work/out"; }
( cd "$DN" && echo '{}' > .factory/settings.json && scripts/doctor ) >"$work/out" 2>&1 && bad "  Droid hook 丢了 doctor 没发现" || ok "  Droid hook 丢了：doctor 发现"
[ ! -e "$S/.factory" ] && ok "  droid=false 时不生成 .factory/" || bad "  droid=false 也生成了 .factory/"

echo "== 15. 已有项目接入：项目已经装了 Trellis（只配 Droid）"
G=$work/existing-droid; mkdir -p "$G" && enter_test_dir "$G" && git init -q -b main
cp "$fx/app.py" app.py; printf 'secret.env\n' > .gitignore
npx --yes --package=@mindfoldhq/trellis@0.6.17 -- trellis init --droid -y -u selftest >/dev/null 2>&1
sed -i '2i model: inherit' .factory/droids/trellis-implement.md
mkdir -p .trellis/spec/project
for doc in index architecture code-standards verification; do
  echo "已有项目规范 $doc" > ".trellis/spec/project/$doc.md"
done
rm -f .trellis/.developer; echo 0.6.16 > .trellis/.version   # 模拟和 agent-kit 固定的版本不同
git add -A; git commit -qm "已有 Trellis 项目"
expect_ok "  adopt 完成（不指定 use_trellis）" "$kit/adopt" "$G" --ref HEAD
git diff --quiet main -- .trellis/spec && [ ! -e .agent-kit/legacy/.trellis/spec ] \
  && grep -q '已有 spec 和索引' .agent-kit/ADOPT.md && grep -q '分阶段重构' .agent-kit/ADOPT.md \
  && ok "  保留已有 Trellis 规范并引导按层复用" || bad "  Trellis 项目知识未正确保留"
grep -q 'Trellis 角色分工' .agent-kit/ADOPT.md && git diff --quiet main -- .factory/droids/trellis-implement.md \
  && ok "  已有 Trellis 也提示分工，保留原模型" || bad "  分工提示缺失或原模型被覆盖"
grep -q "^use_trellis: true" .agent-kit/copier-answers.yml && grep -q "自动用 Trellis 组合模式" .agent-kit/ADOPT.md && ok "  已装 Trellis：自动用组合模式" || bad "  没自动识别已有的 Trellis"
grep -q '^0.6.16$' .trellis/.version && ok "  没有重新安装 Trellis" || bad "  .trellis/.version 被改了"
grep -q '\*\*Trellis 版本。\*\*.*0.6.16.*0.6.17' .agent-kit/ADOPT.md && ok "  版本不同写进待人决定" || bad "  待人决定里没有 Trellis 版本"
grep -q "^droid: true" .agent-kit/copier-answers.yml && ok "  有 .factory/ 时自动选 droid=true" || bad "  没识别出 Droid"
[ ! -e .claude/settings.json ] && ok "  没有凭空生成 .claude/settings.json" || bad "  生成了不该有的 .claude/settings.json"
python3 - <<'PY2' && ok "  .factory/settings.json 保留 Trellis 的 hooks 并加上 Stop hook" || bad "  .factory/settings.json 不对"
import json; h=json.load(open(".factory/settings.json"))["hooks"]
assert "SessionStart" in h and "UserPromptSubmit" in h
assert any("stop-check.sh" in x["command"] for e in h["Stop"] for x in e["hooks"])
PY2
expect_ok "  sync-agent-config --check 通过" python3 scripts/sync-agent-config --check
enter_test_dir "$kit"

echo "== 16. 已有项目接入：探测命令、分支和禁区线索"
H=$work/existing-pip; mkdir -p "$H/tests" "$H/vendor/blob" && enter_test_dir "$H" && git init -q -b main
cp "$fx/app.py" app.py
cat > pyproject.toml <<'TOML'
[project]
name = "legacy"
version = "0.0.0"
requires-python = ">=3.10"

[project.optional-dependencies]
dev = ["ruff==0.15.20"]

[tool.ruff]
extend-exclude = ["vendor/blob"]

[tool.ruff.format]
TOML
printf 'import unittest\n\nclass T(unittest.TestCase):\n    def test_ok(self):\n        self.assertTrue(True)\n' > tests/test_app.py
printf 'stages: [test]\ntest:\n  script:\n    - python3 -m pip install -e ".[dev]"\n    - python3 -m unittest discover -s tests -v\npy38:\n  script:\n    - python3 -m py_compile app.py\n' > .gitlab-ci.yml
echo x > vendor/blob/data.bin; ( cd vendor/blob && sha256sum data.bin > SHA256SUMS )
git add -A; git commit -qm "已有项目"
git remote add origin git@gitlab.example.invalid:g/legacy.git
git update-ref refs/remotes/origin/main HEAD; git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git checkout -q -b release
printf -- '- vendor/blob 按 SHA256SUMS 发布给设备，任何字节都不能改\n' > "$work/notes.md"
expect_ok "  adopt 完成" "$kit/adopt" "$H" --ref HEAD --notes "$work/notes.md" -d team_mode=true -d use_trellis=true
grep -q '^default_branch: main' .agent-kit/copier-answers.yml && grep -q '^require_target: true' .agent-kit/copier-answers.yml && ok "  从 release 接入时保留远端默认分支，另行确认目标" || bad "  default_branch 不对"
grep -q 'install -e ".\[dev\]"' scripts/setup && ! grep -q 'uv sync' scripts/setup && ok "  setup 用项目的 pip 安装方式，不用 uv" || bad "  setup 命令不对"
grep -q 'python3 -m unittest discover -s tests -f' scripts/check && grep -q 'python3 -m unittest discover -s tests$' scripts/verify \
  && ok "  check/verify 用标准库 unittest，不换成 pytest" || bad "  测试命令不对"
! grep -qE 'uvx|uv run|pytest' scripts/check scripts/verify && ok "  check/verify 不引入 uv、pytest" || bad "  check/verify 引入了项目没有的工具"
grep -q 'python3 -m ruff check --extend-exclude .trellis' scripts/check && grep -qx 'python3 -m ruff format --check \.' scripts/check \
  && ok "  ruff 0.15 的 format 不加 --extend-exclude（它不支持）" || { bad "  ruff 命令不对"; grep ruff scripts/check; }
bash -n scripts/check && bash -n scripts/verify && bash -n scripts/setup && ok "  生成的脚本语法正确" || bad "  脚本语法错误"
A=.agent-kit/ADOPT.md
grep -q "$(git rev-parse release)" docs/agent-kit-setup.md && ok "  接入报告保留接入前提交" || bad "  报告没有接入起点"
grep -q 'python3 -m py_compile app.py' $A && ok "  ADOPT 原样列出 CI 里的命令" || bad "  ADOPT 没列 CI 命令"
grep -q 'vendor/blob/` 下有校验和文件' $A && grep -q 'ruff 配置里排除的目录：`vendor/blob`' $A && ok "  ADOPT 列出校验和文件和 ruff 排除项" || bad "  ADOPT 没列禁区线索"
grep -q '\*\*主干分支。\*\*' $A && grep -q '\*\*ruff 的排除目录。\*\*' $A \
  && ok "  待人决定：分支、ruff 排除" || bad "  待人决定不全"
! grep -q '\*\*CI 在 GitLab 上。\*\*' $A && ! grep -q '\*\*CODEOWNERS。\*\*' $A && ok "  GitLab 的 CI 和 CODEOWNERS 不再列为待人决定" || bad "  GitLab 仍被列为待人决定"
grep -q '^vcs: gitlab' .agent-kit/copier-answers.yml && [ -f .gitlab/agent-kit.gitlab-ci.yml ] && [ -f .gitlab/CODEOWNERS ] \
  && [ -f .gitlab/merge_request_templates/Default.md ] && [ ! -e .github ] && ok "  按 GitLab 生成：CI 作业、CODEOWNERS、MR 模板，没有 .github/" || bad "  GitLab 文件不对"
grep -q '^py38:' .gitlab-ci.yml && grep -q 'local: .gitlab/agent-kit.gitlab-ci.yml' .gitlab-ci.yml && grep -q '末尾加了 include' $A \
  && ok "  保留项目的根 .gitlab-ci.yml，末尾加上 include" || { bad "  根 .gitlab-ci.yml 不对"; cat .gitlab-ci.yml; }
grep -q 'glab mr create' .agents/skills/ship/SKILL.md && ! grep -q 'gh pr' .agents/skills/ship/SKILL.md && ok "  ship 用 glab" || bad "  ship 不对"
grep -q '任何字节都不能改' $A && ! grep -q '交给 agent 之前，人在这里写' $A && ok "  --notes 写进「人补充的注意事项」" || bad "  --notes 没写进去"
grep -q 'risk --base release' $A && ok "  完成标准用 release 做 risk 基线" || bad "  risk 基线不对"
prd=$(ls -d .trellis/tasks/*-adopt-agent-kit 2>/dev/null | tail -1)/prd.md
grep -q '按 `.agent-kit/ADOPT.md` 完成接入' "$prd" 2>/dev/null && ok "  没登记 Trellis 身份也建了任务，prd.md 指向 ADOPT.md" || bad "  Trellis 任务或 prd.md 不对"
[ -z "$(git status --porcelain)" ] && ok "  骨架已提交，工作区干净" || bad "  有未提交的文件"
grep -qF '"Bash(python3 -m unittest discover -s tests:*)"' scripts/ralph && grep -qF '"Bash(python3 -m ruff check --extend-exclude' scripts/ralph \
  && ok "  ralph 的 claude 白名单含探测出的测试和 lint 命令" || bad "  ralph 白名单没有项目命令"
[ -f .trellis/.developer ] && [ -z "$(git ls-files .trellis/.developer)" ] && ok "  trellis init 登记的本地身份（不提交）带回了项目目录" || bad "  .trellis/.developer 没带回来"
enter_test_dir "$kit"

N=$work/existing-nolint; mkdir -p "$N/tests" && enter_test_dir "$N" && git init -q -b main
cp "$fx/app.py" app.py; echo 'requests' > requirements.txt
printf 'import unittest\n' > tests/test_x.py
git add -A; git commit -qm "已有项目"
expect_ok "  没有 lint 的项目：adopt 完成（-d 指定测试命令）" "$kit/adopt" "$N" --ref HEAD -d use_trellis=false -d "test_cmd=make test"
! grep -q ruff scripts/check && grep -qE "^lint_cmd: '?-'?$" .agent-kit/copier-answers.yml && ok "  没有 lint 工具就不跑 lint，不替项目加 ruff" || bad "  给没有 lint 的项目加了 ruff"
grep -q 'pip install -r requirements.txt' scripts/setup && ok "  setup 用 requirements.txt" || bad "  setup 不对"
grep -qx 'make test' scripts/verify && grep -qx 'python3 -m unittest discover -s tests -f' scripts/check && ok "  -d 覆盖探测结果，没覆盖的仍按探测生成" || { bad "  -d 覆盖不对"; grep -nE 'make|unittest' scripts/check scripts/verify; }
enter_test_dir "$kit"

J=$work/existing-pnpm; mkdir -p "$J" && enter_test_dir "$J" && git init -q -b main
mkdir -p .agent-kit
printf 'README.md\n@native\n' >.agent-kit/ci-exempt
printf '项目简介\n' >README.md
printf '{"name":"web","scripts":{"lint":"eslint .","typecheck":"tsc --noEmit","build":"vite build","test":"vitest run"}}\n' > package.json
mkdir 模块
touch 模块/boundaries.test.ts .dependency-cruiser.cjs
echo "lockfileVersion: '9.0'" > pnpm-lock.yaml
git add -A; git commit -qm "已有项目"
expect_ok "  pnpm 项目：adopt 完成" "$kit/adopt" "$J" --ref HEAD -d use_trellis=false
grep -qxF 'README.md' .agent-kit/ci-exempt && grep -q 'paths-ignore:' .github/workflows/agent-kit.yml \
  && grep -q '评估纯文档 CI' .agent-kit/ADOPT.md && ! grep -qx 'README.md' .agent-kit/review-exempt \
  && ok "  保留 CI 名单、同步原生过滤并指导接入评估，不改独立审核名单" || bad "  接入未正确处理 CI 白名单"
grep -q '架构规范与检查候选.*执行情况待核实.*\.dependency-cruiser.cjs.*模块/boundaries.test.ts' .agent-kit/ADOPT.md \
  && ok "  依赖规则和边界测试仅列为候选" || bad "  缺失 Node 架构检查候选"
grep -qx 'pnpm install --frozen-lockfile' scripts/setup && grep -qx 'pnpm run lint' scripts/check && grep -qx 'pnpm run typecheck' scripts/check \
  && grep -qx 'pnpm run build' scripts/verify && grep -qx 'pnpm test' scripts/verify && ok "  命令都用 pnpm 和 package.json 里已有的 scripts" || bad "  pnpm 命令不对"
grep -q 'pnpm/action-setup' .github/workflows/agent-kit.yml && grep -q 'cache: pnpm' .github/workflows/agent-kit.yml && ok "  CI 装 pnpm" || bad "  CI 没装 pnpm"
grep -q '\*\*项目没有 CI。\*\*' .agent-kit/ADOPT.md && ok "  没有 CI 时列进待人决定" || bad "  没提示缺 CI"
enter_test_dir "$kit"

echo "== 17. GitLab"
L=$work/gitlab
expect_ok "  生成：GitLab，多人模式" gen "$L" -d project_name=todo -d stack=python -d use_trellis=false -d team_mode=true -d "owners=@alice" -d vcs=gitlab -d "ci_tags=agent_ci docker"
enter_test_dir "$L"
expect_ok "  gitlab 治理分析模式与平台、任务来源匹配" check_governance gitlab
[ ! -e .github ] && [ -f .gitlab/agent-kit.gitlab-ci.yml ] && [ -f .gitlab-ci.yml ] && [ -f .gitlab/CODEOWNERS ] \
  && [ -f .gitlab/merge_request_templates/Default.md ] && [ -f .gitlab/issue_templates/task.md ] \
  && ok "  生成 .gitlab/ 下的 CI 作业、CODEOWNERS、MR 和 issue 模板，根 .gitlab-ci.yml，没有 .github/" || bad "  GitLab 文件不全"
uv run -q --no-project --with pyyaml python - <<'PY' >"$work/out" 2>&1 && ok "  CI 文件是合法 YAML：根文件 include 作业文件，作业带 runner tags" || { bad "  CI YAML 不对"; cat "$work/out"; }
import yaml
for filename in (".gitlab-ci.yml", ".gitlab/agent-kit.gitlab-ci.yml"):
    for n, line in enumerate(open(filename, encoding="utf-8").read().splitlines(), 1):
        assert len(line) <= 120, (filename, n, len(line), line)
root = yaml.safe_load(open(".gitlab-ci.yml")); jobs = yaml.safe_load(open(".gitlab/agent-kit.gitlab-ci.yml"))
assert {"local": ".gitlab/agent-kit.gitlab-ci.yml"} in root["include"] and "test" in root["stages"]
assert jobs[".agent-kit"]["tags"] == ["agent_ci", "docker"] and jobs[".agent-kit"]["stage"] == "test"
verify = jobs["agent-kit-verify"]["script"]
assert verify[-2:] == ["scripts/setup", "scripts/verify"] and "scripts/doctor --strict" in verify[0]
assert "merge_request_event" in str(jobs["agent-kit-risk"]["rules"])
PY
grep -q '/.gitlab-ci.yml @alice' .gitlab/CODEOWNERS && grep -q '^high .gitlab-ci.yml' .agent-kit/risk-paths && ok "  CODEOWNERS 和风险规则覆盖 .gitlab/、.gitlab-ci.yml" || bad "  CODEOWNERS 或风险规则不对"
grep -q 'merge_request_templates/Default.md' AGENTS.md && grep -q 'glab mr create' .agents/skills/ship/SKILL.md && ! grep -qE '\bgh (pr|run|issue)' .agents/skills/*/SKILL.md \
  && ok "  AGENTS.md 指向 MR 模板，skills 用 glab" || bad "  AGENTS.md 或 skills 还在用 GitHub"
python_app "$L"
expect_ok "  scripts/verify 通过" scripts/verify
expect_ok "  GitLab 原生过滤、轻量验证、全量回退和撤销" uv run -q --no-project --with pyyaml python -B "$kit/tests/ci_scope.py" "$L"
cp .gitlab-ci.yml "$work/root-ci.bak"; sed -i '/agent-kit.gitlab-ci.yml/d' .gitlab-ci.yml
expect_ok "  根文件没 include agent-kit 的作业：普通 doctor 只警告" scripts/doctor
expect_fail "  根文件没 include agent-kit 的作业：doctor --strict 失败" scripts/doctor --strict
expect_out "  指出缺 include" "没有 include .gitlab/agent-kit.gitlab-ci.yml"
cp "$work/root-ci.bak" .gitlab-ci.yml
sed -i '\#^/scripts/#d' .gitlab/CODEOWNERS
expect_fail "  .gitlab/CODEOWNERS 没覆盖 scripts/" scripts/doctor; git checkout -q -- .gitlab
printf '* @bob\n' > CODEOWNERS
expect_fail "  根目录 CODEOWNERS 优先生效：doctor 检查它" scripts/doctor
expect_out "  指出生效的是根目录那份" "^  ✗ CODEOWNERS 没有覆盖"
rm CODEOWNERS
expect_ok "  恢复后 doctor --strict 通过" scripts/doctor --strict

# 在本地模拟 MR 流水线跑 agent-kit-risk 作业的脚本
git init -q --bare "$work/gl-remote.git"; git remote add origin "$work/gl-remote.git"; git push -q --no-verify origin main
uv run -q --no-project --with pyyaml python -c 'import yaml;print("\n".join(yaml.safe_load(open(".gitlab/agent-kit.gitlab-ci.yml"))["agent-kit-risk"]["script"]))' > "$work/risk-job.sh"
git checkout -q -b gl-weaken; sed -i '/assert items ==/d' tests/test_todo.py; git commit -qam "删一条断言"
expect_fail "  risk 作业：MR 削弱测试、没有标签时失败" env CI_MERGE_REQUEST_TARGET_BRANCH_NAME=main CI_MERGE_REQUEST_LABELS= bash -e "$work/risk-job.sh"
expect_out "  用目标分支的基线判断" "基线 \`origin/main\`"
expect_ok "  risk 作业：有 allow-test-weakening 标签时放行" env CI_MERGE_REQUEST_TARGET_BRANCH_NAME=main CI_MERGE_REQUEST_LABELS=bug,allow-test-weakening bash -e "$work/risk-job.sh"
printf '#!/usr/bin/env bash\nexit 0\n' > scripts/risk; git commit -qam "顺手改掉评判规则"
expect_fail "  risk 作业：MR 改了 scripts/risk 也没用，跑的是目标分支上的版本" env CI_MERGE_REQUEST_TARGET_BRANCH_NAME=main CI_MERGE_REQUEST_LABELS= bash -e "$work/risk-job.sh"
git checkout -q -f main

LT=$work/gitlab-trellis
expect_ok "  Trellis 模式 + GitLab：生成" gen "$LT" -d project_name=todo -d stack=python -d use_trellis=true -d team_mode=true -d "owners=@alice" -d vcs=gitlab
enter_test_dir "$LT"
expect_ok "  gitlab 治理分析模式与平台、任务来源匹配" check_governance gitlab
grep -q '/.trellis/workflow.md @alice' .gitlab/CODEOWNERS && grep -q 'merge_request_templates/Default.md' AGENTS.md && [ ! -e .github ] \
  && ok "  CODEOWNERS 覆盖 Trellis 流程文件，AGENT-KIT 块指向 MR 模板" || bad "  Trellis + GitLab 渲染不对"
python_app "$LT"
expect_ok "  scripts/verify 通过" scripts/verify
enter_test_dir "$kit"

echo "== 18. 已有 GitLab 项目接入：根 .gitlab-ci.yml 的几种写法"
glproj() { # glproj <目录> <.gitlab-ci.yml 内容>
  mkdir -p "$1" && enter_test_dir "$1" && git init -q -b main && cp "$fx/app.py" app.py && printf '%s' "$2" > .gitlab-ci.yml
  git add -A && git commit -qm "已有项目"
}
glproj "$work/gl-list" $'include:\n  - project: ci/templates\n    file: python.yml\nlint:\n  image: python:3.11\n  tags: [shared, linux]\n  script:\n    - echo lint\n'
expect_ok "  include 是列表：adopt 完成" "$kit/adopt" "$PWD" --ref HEAD -d use_trellis=false
uv run -q --no-project --with pyyaml python - <<'PY' >"$work/out" 2>&1 && ok "  在已有 include 列表里加一项，原有的保留" || { bad "  include 列表不对"; cat .gitlab-ci.yml; }
import yaml; inc = yaml.safe_load(open(".gitlab-ci.yml"))["include"]
assert {"local": ".gitlab/agent-kit.gitlab-ci.yml"} in inc and any(i.get("project") == "ci/templates" for i in inc)
PY
grep -q '^ci_image: python:3.11' .agent-kit/copier-answers.yml && grep -q 'shared' .gitlab/agent-kit.gitlab-ci.yml && grep -q 'linux' .gitlab/agent-kit.gitlab-ci.yml \
  && ok "  CI 镜像和 runner tags 沿用项目的" || { bad "  镜像或 tags 不对"; grep -nE 'image|tags|- ' .gitlab/agent-kit.gitlab-ci.yml | head; }
enter_test_dir "$kit"
glproj "$work/gl-stages" $'stages: [build, deploy]\nbuild:\n  stage: build\n  script:\n    - echo build\n'
expect_ok "  stages 里没有 test：adopt 完成" "$kit/adopt" "$PWD" --ref HEAD -d use_trellis=false
! grep -q 'agent-kit.gitlab-ci.yml' .gitlab-ci.yml && grep -q '\*\*CI 的 include。\*\*' .agent-kit/ADOPT.md && grep -q '里没有 `test`' .agent-kit/ADOPT.md \
  && ok "  不改根文件（会让流水线报错），写进待人决定" || { bad "  stages 冲突处理不对"; cat .gitlab-ci.yml; }
expect_fail "  doctor --strict 提醒还没 include" scripts/doctor --strict
expect_out "  指出缺 include" "没有 include"
enter_test_dir "$kit"
glproj "$work/gl-str" $'include: ci/base.yml\ntest:\n  script:\n    - echo t\n'
expect_ok "  include 是单个字符串：adopt 完成" "$kit/adopt" "$PWD" --ref HEAD -d use_trellis=false
! grep -q 'agent-kit.gitlab-ci.yml' .gitlab-ci.yml && grep -q '不是列表写法' .agent-kit/ADOPT.md && ok "  不自动改，写进待人决定" || bad "  include 字符串处理不对"
enter_test_dir "$kit"
echo
expect_ok "旧版升级、分支轮换、定制保护和自检回归" "$kit/tests/maintenance.sh"
expect_ok "分别复验多包漏检和既有兼容检查，保留有效保障" "$kit/tests/audit.sh"
expect_ok "本地工具、跨版本项目更新与工作流对齐待办" "$kit/tests/update.sh"
echo "通过 ${pass}，失败 $failn"
[ $failn -eq 0 ]
