#!/usr/bin/env bash
# 只用临时仓库做发布、安装和跨版本升级，覆盖真实 Copier 和 Trellis。
set -euo pipefail
kit=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'echo "失败于第 $LINENO 行" >&2' ERR
export AGENT_KIT_HOME="$work/local kit"
src="$work/releases"
cli="$AGENT_KIT_HOME/agent-kit"
answers=.agent-kit/copier-answers.yml
task=.agent-kit/UPDATE.md

reject() {
  local pattern=$1; shift
  if "$@" >"$work/rejection" 2>&1; then echo "应当拒绝 $*"; exit 1; fi
  grep -qF "$pattern" "$work/rejection" || { cat "$work/rejection"; exit 1; }
}
save() { git add -A; git commit -qm "$1"; }
clean() { test -z "$(git status --porcelain)"; }
release() { git -C "$src" commit -qm "$1" --allow-empty && git -C "$src" tag "$1"; }
project() {
  local dst=$1; shift
  copier copy --trust --defaults -q -d stack=other -d 'test_cmd=test -s AGENTS.md' "$@" "$src" "$work/$dst" >"$work/copy.log" 2>&1 || { cat "$work/copy.log"; exit 1; }
  cd "$work/$dst"
  if [ ! -d .git ]; then git init -qb main; fi
  git config core.hooksPath .githooks
  printf '#!/bin/sh\ntest -s AGENTS.md\n' >scripts/smoke
  for doc in docs/architecture.md .trellis/spec/project/architecture.md; do
    if [ -f "$doc" ]; then echo '模块职责' >"$doc"; fi
  done
  save init
}

# 包含发布前未提交的新文件，也可在发布后的全新 clone 中重跑。
git clone -q "$kit" "$src"
(cd "$kit" && git ls-files -co --exclude-standard -z | tar --null -T - -cf -) | tar -C "$src" -xf -
git -C "$src" add -A
release v7.9.0
git -C "$src" tag v99.0.0-rc.1
cd "$work"
"$kit/agent-kit" upgrade --source "$src" --dry-run
test ! -e "$AGENT_KIT_HOME"
reject "缺少 agent-kit" "$kit/agent-kit" upgrade --source "$src" --ref v0.5.1
test ! -e "$AGENT_KIT_HOME"
"$kit/agent-kit" upgrade --source "$src"
test "$("$cli" version)" = 'agent-kit v7.9.0'
reject "不是已登记" env AGENT_KIT_HOME="$src" "$kit/agent-kit" upgrade
reject "拒绝降级" "$cli" upgrade --ref v0.5.1
echo '  ✓ 只取稳定版本，不修改开发仓库，不安装旧版或降级'

project fresh --vcs-ref v7.9.0
test ! -e "$task"
"$cli" set review_mode=strict
test ! -e "$task"
save strict
"$cli" update
clean
project legacy --vcs-ref v0.4.0
"$cli" status >"$work/status"
grep -q 'v0.4.0' "$work/status"
"$cli" update --dry-run >"$work/old"
grep -q '严格审核' "$work/old"
clean
"$cli" update
grep -qx 'review_mode: strict' "$answers"
grep -q 'v0.4.0' "$task"
"$cli" doctor --strict
echo '  ✓ 旧入口不参与升级，保留旧审核策略，新装、改参、同版本不留任务'

project light --vcs-ref v0.5.1 -d review_mode=light
git -C "$AGENT_KIT_HOME" tag -d v0.5.1
reject "缺少历史标签 v0.5.1" "$cli" update
clean
"$cli" upgrade
git checkout -qb occupied
echo '项目已有文档' >"$task"
save occupied
reject "不能覆盖" "$cli" update
clean
git checkout -q main
git checkout -qb compat
scripts/kit upgrade --ref v7.9.0
grep -q 'v0.5.1.*v7.9.0' "$task"
save compat
git checkout -q main
echo '未提交' >local.txt
reject "先提交" "$cli" update
save notes
reject "与 --ref 不同" "$cli" update --ref v7.10.0
# 模拟原始模板目录在换机后失效，本机 CLI 能独立预览、应用、改参。
mv "$src" "$work/offline"
"$cli" status
reject 'git 执行失败' "$cli" status --check
grep -q '项目 agent-kit v0.5.1' "$work/rejection"
(cd docs && "$cli" update --diff >"$work/preview")
grep -q 'diff --git a/.agent-kit/UPDATE.md' "$work/preview"
clean
"$cli" update --ref v7.9.0
grep -Fxq "_src_path: $src" "$answers"
grep -qx 'review_mode: light' "$answers"
grep -Fq '升级后全盘审核' "$task"
grep -Fq '升级后全盘审核' docs/agent-kit.md
git add "$task"
git diff --cached --check -- "$task"
echo '已核对架构，保留现有策略。' >>"$task"
save updated
"$cli" set build_cmd=-
save settings
"$cli" status --customizations >"$work/status"
grep -q '工作流对齐待办' "$work/status"
"$cli" update
clean
mv "$work/offline" "$src"
echo '  ✓ 预览、冲突保护、原路径失效、项目选项和待办进度'

project team --vcs-ref v0.5.1 -d use_trellis=true -d default_branch=develop
printf 'hooks:\n  after_create:\n    - touch %s/unexpected-hook\n' "$work" >>.trellis/config.yaml
python3 .trellis/scripts/task.py create '原有工作' --description '当前任务' --slug original --no-start >/dev/null 2>&1
mv "$work/unexpected-hook" "$work/hook-control"
echo original >.trellis/.current-task
save original
"$cli" update --dry-run >"$work/team-preview"
grep -q 'align-agent-kit/prd.md' "$work/team-preview"
clean
"$cli" update
test ! -f "$work/unexpected-hook"
test ! -f "$task"
test "$(cat .trellis/.current-task)" = original
git diff --exit-code HEAD -- .trellis/config.yaml .trellis/spec .trellis/tasks/*-original
dir=$(echo .trellis/tasks/*-align-agent-kit)
python3 .trellis/scripts/task.py validate "$dir"
grep -q '.agent-kit/project-rules.md' "$dir/implement.jsonl"
grep -q '.trellis/spec/project/verification.md' "$dir/check.jsonl"
grep -q '"status": "planning"' "$dir/task.json"
grep -q '"base_branch": "develop"' "$dir/task.json"
grep -q '升级后全盘审核' "$dir/prd.md"
git add "$dir/prd.md"
git diff --cached --check -- "$dir/prd.md"
echo '用户的决定' >>"$dir/prd.md"
python3 .trellis/scripts/task.py add-context "$dir" check .trellis/spec/project/architecture.md '已有边界'
save team
"$cli" doctor --strict
echo '  ✓ Trellis 创建未启动任务，不触发项目钩子或改当前任务'

release v7.10.0
"$cli" status --check >"$work/status"
grep -q '本地 agent-kit v7.9.0' "$work/status"
grep -q '上游稳定版 v7.10.0' "$work/status"
"$cli" upgrade --dry-run
test "$("$cli" version)" = 'agent-kit v7.9.0'
"$cli" upgrade
clean
test "$("$cli" version)" = 'agent-kit v7.10.0'
"$cli" update
test "$(find .trellis/tasks -name '*-align-agent-kit*' | wc -l)" -eq 1
grep -q 'v0.5.1.*v7.10.0' "$dir/prd.md"
grep -q '用户的决定' "$dir/prd.md"
git diff --exit-code HEAD -- "$dir/task.json" "$dir/check.jsonl" "$dir/implement.jsonl"
save update
mkdir -p .trellis/tasks/archive/2026-01
git mv "$dir" .trellis/tasks/archive/2026-01/
save archive
"$cli" status >"$work/status"
if grep -q '工作流对齐待办' "$work/status"; then exit 1; fi
cd "$work/light"
"$cli" update
grep -q 'v0.5.1.*v7.10.0' "$task"
grep -q '已核对架构' "$task"
scripts/verify
save update
git rm -q "$task"
save done
"$cli" update
clean
echo '  ✓ 语义版本顺序、连续升级去重、笔记保留、任务完成与归档'

release v7.10.1
"$cli" upgrade
cd "$work/team"
git checkout -qb fallback
echo 'raise SystemExit(2)' >.trellis/scripts/task.py
save fallback
"$cli" update >"$work/fallback" 2>&1
grep -q '改用轻量任务' "$work/fallback"
grep -q 'v7.10.0.*v7.10.1' "$task"
save lightweight
git checkout -q develop
scripts/kit upgrade
git diff --exit-code HEAD -- .trellis/tasks/archive
grep -q 'v7.10.0.*v7.10.1' .trellis/tasks/*-align-agent-kit*/prd.md
test ! -f "$work/unexpected-hook"
cd "$work/light"
"$cli" update
grep -q 'v7.10.0.*v7.10.1' "$task"
git -C "$src" tag -f v0.5.1
reject "git 执行失败" "$cli" upgrade
test "$(git -C "$AGENT_KIT_HOME" rev-parse v0.5.1)" = "$(git -C "$kit" rev-parse v0.5.1)"
echo '修改过的本地工具' >>"$AGENT_KIT_HOME/README.md"
reject "安装目录有改动" "$cli" upgrade
echo '  ✓ 再升级时新建待办，保留归档和本地改动'
