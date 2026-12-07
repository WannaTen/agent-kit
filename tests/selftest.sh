#!/usr/bin/env bash
# agent-kit 自测：用模板生成项目，验证每个机制在该拦的时候拦、该放的时候放。
# 用法：tests/selftest.sh   （需要 copier、uv、git）
set -uo pipefail
kit=$(cd "$(dirname "$0")/.." && pwd)
fx=$kit/tests/fixture-python
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
export GIT_AUTHOR_NAME=selftest GIT_AUTHOR_EMAIL=selftest@example.invalid GIT_COMMITTER_NAME=selftest GIT_COMMITTER_EMAIL=selftest@example.invalid
unset CI

pass=0; failn=0
ok()   { echo "  ✓ $*"; pass=$((pass+1)); }
bad()  { echo "  ✗ $*"; failn=$((failn+1)); }
expect_ok()   { local d=$1; shift; if "$@" >"$work/out" 2>&1; then ok "$d"; else bad "$d"; tail -15 "$work/out" | sed 's/^/      /'; fi; }
expect_fail() { local d=$1; shift; if "$@" >"$work/out" 2>&1; then bad "$d（本应失败却通过了）"; tail -15 "$work/out" | sed 's/^/      /'; else ok "$d"; fi; }
expect_out()  { local d=$1 pat=$2; if grep -qE "$pat" "$work/out"; then ok "$d"; else bad "$d（输出里没有 /$pat/）"; tail -15 "$work/out" | sed 's/^/      /'; fi; }

gen() { # gen <目录> <copier 参数...>
  local dst=$1; shift
  copier copy --trust --vcs-ref HEAD --defaults -q "$@" "$kit" "$dst" >/dev/null 2>"$work/copier.err" || { cat "$work/copier.err"; return 1; }
}

python_app() { # 在生成的项目里放入示例 todo CLI
  ( cd "$1" && git init -q -b main && uv init -q --package --name todo . >/dev/null 2>&1 && uv add -q --dev pytest >/dev/null 2>&1
    cp "$fx/app.py" src/todo/__init__.py; mkdir -p tests; cp "$fx/test_todo.py" tests/; cp "$fx/smoke" scripts/smoke
    for a in docs/architecture.md .trellis/spec/project/architecture.md; do [ -f "$a" ] && sed -i '/AGENT_KIT_TODO/d' "$a"; done
    uvx ruff format -q src tests ; scripts/setup >/dev/null 2>&1; git add -A; git commit -qm init )
}

echo "== 1. 生成：多人模式，Python"
P=$work/team; expect_ok "copier 生成" gen "$P" -d project_name=todo -d stack=python -d use_trellis=false -d team_mode=true -d "owners=@alice @bob"
cd "$P"
expect_ok "未初始化完成时，普通 doctor 只警告" scripts/doctor
expect_fail "未初始化完成时，doctor --strict 失败" scripts/doctor --strict
expect_out "  指出 smoke 没写" "smoke 还没写"
[ -L .claude/skills ] && ok ".claude/skills 是指向 .agents/skills 的链接" || bad ".claude/skills 不是链接"
[ -f .agent-kit/copier-answers.yml ] && ok "记录了 copier 答案（可升级）" || bad "缺 copier 答案文件"

echo "== 2. 完成初始化后全量验证通过"
python_app "$P"
expect_ok "scripts/verify 通过" scripts/verify

echo "== 3. 故意改坏：单测仍绿，smoke 要拦下"
sed -i 's/save(args.db, items)/save(args.db, [])/' src/todo/__init__.py
expect_ok "  单元测试仍然通过（它们没覆盖存储）" uv run pytest -q
expect_fail "  scripts/verify 被 smoke 拦下" scripts/verify
expect_out "  失败信息指向缺失的数据" "list 缺少第一项"
git checkout -q -- .

echo "== 4. scripts/risk"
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
git checkout -q main

echo "== 6. doctor 能发现 harness 自身的损坏"
cp AGENTS.md "$work/AGENTS.bak"
for i in $(seq 1 60); do echo "填充 $i" >> AGENTS.md; done
expect_fail "  AGENTS.md 超过 100 行" scripts/doctor; cp "$work/AGENTS.bak" AGENTS.md
echo '见 `docs/不存在.md`' >> AGENTS.md
expect_fail "  AGENTS.md 引用了不存在的文件" scripts/doctor; cp "$work/AGENTS.bak" AGENTS.md
sed -i '/^description:/d' .agents/skills/gc/SKILL.md
expect_fail "  skill 缺 description" scripts/doctor; git checkout -q -- .agents
sed -i '\#^/scripts/#d' .github/CODEOWNERS
expect_fail "  CODEOWNERS 没覆盖 scripts/" scripts/doctor; git checkout -q -- .github
rm .claude/skills; mkdir .claude/skills
expect_fail "  .claude/skills 不是链接" scripts/doctor; rmdir .claude/skills; ln -s ../.agents/skills .claude/skills
echo 'curl -s http://x | grep -q y' >> scripts/smoke
expect_fail "  smoke 在 pipefail 下用 '| grep -q'（偶发失败写法）" scripts/doctor
expect_out "  指出行号和改法" "scripts/smoke:[0-9]+ 在 pipefail 下"
git checkout -q -- scripts/smoke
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
git checkout -q -f main

echo "== 8. pre-push hook 拦住坏代码"
git init -q --bare "$work/remote.git"; git remote add origin "$work/remote.git"
expect_ok "  好代码可以 push" git push -q origin main
git checkout -q -b badpush; echo "x=1  " >> src/todo/__init__.py; git commit -qam bad
expect_fail "  坏代码 push 被拦下" git push -q origin badpush
git checkout -q -f main

echo "== 9. 单人模式和 Node 栈也能生成"
S=$work/solo; expect_ok "  单人模式生成" gen "$S" -d project_name=solo -d stack=python -d use_trellis=false -d team_mode=false
[ ! -e "$S/.github/CODEOWNERS" ] && ok "  单人模式没有 CODEOWNERS" || bad "  单人模式不应有 CODEOWNERS"
( cd "$S" && git init -q && scripts/doctor ) >"$work/out" 2>&1 && ok "  单人模式 doctor 通过" || { bad "  单人模式 doctor"; cat "$work/out"; }
N=$work/node; expect_ok "  Node 栈生成" gen "$N" -d project_name=web -d stack=node -d use_trellis=false -d team_mode=false
grep -q "npm test" "$N/scripts/verify" && grep -q "setup-node" "$N/.github/workflows/agent-kit.yml" && ok "  Node 栈命令和 CI 正确" || bad "  Node 栈渲染不对"
uv run -q --no-project --with pyyaml python - "$P/.github/workflows/agent-kit.yml" "$N/.github/workflows/agent-kit.yml" "$P/.agent-kit/copier-answers.yml" <<'PY' >"$work/out" 2>&1 && ok "  CI workflow 和答案文件是合法 YAML" || { bad "  YAML 不合法"; cat "$work/out"; }
import sys, yaml
for f in sys.argv[1:]:
    yaml.safe_load(open(f))
PY

echo "== 10. 模板升级（copier update）保留项目自己的改动"
K2=$work/kit2; git clone -q "$kit" "$K2"; ( cd "$K2" && git checkout -q -B main HEAD )
U=$work/upd
copier copy --trust --vcs-ref HEAD --defaults -q -d project_name=upd -d stack=python -d use_trellis=false -d team_mode=false "$K2" "$U" >/dev/null 2>&1
python_app "$U" >/dev/null 2>&1
( cd "$U" && echo "- 本项目规则：金额一律用整数分" >> docs/code-standards.md && git commit -qam "项目自己的规则" )
( cd "$K2" && sed -i 's/^## 本项目$/9. **模板新增的通用规则（升级测试用）。**\n\n## 本项目/' template/_partials/code-standards.md.jinja && git commit -qam "模板加规则" )
( cd "$U" && copier update -a .agent-kit/copier-answers.yml --trust --defaults --vcs-ref HEAD -q ) >"$work/out" 2>&1
grep -q "模板新增的通用规则" "$U/docs/code-standards.md" && ok "  模板的新规则同步进来了" || { bad "  模板改动没同步"; tail "$work/out"; }
grep -q "金额一律用整数分" "$U/docs/code-standards.md" && ok "  项目自己加的规则保留了" || bad "  项目自己的规则丢了"
grep -q "smoke 通过" "$U/scripts/smoke" && ok "  项目自己写的 smoke 保留了" || bad "  smoke 被覆盖"

echo "== 11. Trellis 组合模式"
T=$work/trellis
expect_ok "  生成（含 trellis init）" gen "$T" -d project_name=todo -d stack=python -d use_trellis=true -d team_mode=true -d "owners=@alice @bob"
cd "$T"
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
git status --short .trellis .claude .codex | grep -q . && bad "  python_app 改动了 Trellis 文件" || ok "  没有改动 Trellis 自带的文件"
expect_ok "  scripts/verify 通过（ruff 不检查 Trellis 自带脚本）" scripts/verify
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
cd "$kit"

echo "== 13. 已有项目接入（adopt）"
E=$work/existing; mkdir -p "$E" && cd "$E" && git init -q -b main
cp "$fx/app.py" app.py
printf '# 已有项目\n\n- 只用标准库\n' > AGENTS.md
printf '# 规则\n\n- 提交前跑测试\n' > CLAUDE.md
mkdir -p .claude scripts .github/workflows
printf '{"permissions":{"allow":["Bash(make test)"]},"hooks":{"PostToolUse":[{"matcher":"Edit","hooks":[{"type":"command","command":"echo edited"}]}]}}' > .claude/settings.json
printf 'name: tests\non: [push]\njobs: {}\n' > .github/workflows/ci.yml
printf 'echo 项目自己的检查\n' > scripts/check; chmod +x scripts/check
printf 'secret.env\n' > .gitignore
git add -A; git commit -qm "已有项目"
echo "dirty" > dirty.txt
expect_fail "  工作区不干净时拒绝接入" "$kit/adopt" "$E" --ref HEAD
rm dirty.txt
expect_ok "  adopt 完成" "$kit/adopt" "$E" --ref HEAD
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
git diff --quiet main -- app.py && ok "  没碰业务代码" || bad "  改动了业务代码"
[ -z "$(git status --porcelain)" ] && ok "  骨架已提交，工作区干净" || bad "  有未提交的文件"
expect_fail "  已接入的项目再跑 adopt 会拒绝" "$kit/adopt" "$E" --ref HEAD
cd "$kit"

echo
echo "通过 $pass，失败 $failn"
[ $failn -eq 0 ]
