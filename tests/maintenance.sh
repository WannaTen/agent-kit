#!/usr/bin/env bash
# 独立测试旧项目首次升级、分支轮换和自检。所有模板提交、项目改动均在临时仓库。
set -euo pipefail
kit=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() { echo "失败 $*" >&2; exit 1; }
reject() {
  local pattern=$1; shift
  if "$@" >"$work/rejection" 2>&1; then fail "应当拒绝 $*"; fi
  grep -q "$pattern" "$work/rejection" || { cat "$work/rejection"; fail "$* 缺少 $pattern"; }
}
save() { git add -A; git commit -qm "$1"; }
clean() { [ -z "$(git status --porcelain)" ] || fail "工作区被改动"; }

git clone -q "$kit" "$work/new"
(cd "$kit" && git ls-files -co --exclude-standard -z | tar --null -T - -cf -) | tar -C "$work/new" -xf -
cd "$work/new"
git add -A
git commit -q --allow-empty -m snapshot
git clone -q . "$work/old"
cli=$work/new/template/scripts/kit
copier copy --trust --defaults -q --vcs-ref v0.4.0 -d stack=other -d test_cmd='test -f AGENTS.md' \
  -d default_branch=dev_1217 -d vcs=gitlab "$work/old" "$work/project"
cd "$work/project"
git init -q -b main
echo 'high src/ledger/*' >>.agent-kit/risk-paths
echo '自定义事项' >>AGENTS.md
echo '自定义规范' >>docs/code-standards.md
sed -i '2i\  "permissions": {"allow": ["Read"]},' .claude/settings.json
printf '#!/bin/sh\ntest -s AGENTS.md\n' >scripts/smoke
echo '项目结构' >docs/architecture.md
git config core.hooksPath .githooks
save legacy
mv "$work/old" "$work/moved"
upgrade=("$cli" upgrade --source "$work/new" --ref HEAD)
# 真正改过模板原有规则时，不能当成纯追加，也不能默默按模板覆盖。
git checkout -qb edit-rule
sed -i 's|^medium docs/architecture.md|low docs/architecture.md|' .agent-kit/risk-paths
save edited
reject '冲突' "${upgrade[@]}" --dry-run
clean
git checkout -q main
reject 'unrecognized arguments' "${upgrade[@]}" --dry-ru
"${upgrade[@]}" --dry-run --diff > "$work/preview"
grep -q 'diff --git a/scripts/kit' "$work/preview"
grep -q '涉及项目定制 AGENTS.md' "$work/preview"
clean
[ "$(git config core.hooksPath)" = .githooks ]
"${upgrade[@]}"
grep -qx 'review_mode: strict' .agent-kit/copier-answers.yml
grep -q 'v0.4.0' .agent-kit/UPDATE.md
grep -q '自定义事项' AGENTS.md
grep -Fq '.agent-kit/project-rules.md' AGENTS.md
scripts/kit rules > "$work/rules"
grep -Fq '.agent-kit/planning.md' "$work/rules"
grep -Fq '.agent-kit/planning.md' AGENTS.md
test -s .agent-kit/planning.md
grep -Fq '.agent-kit/project-rules.md' "$work/rules"
grep -q '项目规范默认只读' AGENTS.md
grep -q '仅当规范有改动' .agents/skills/ship/SKILL.md
grep -q '已保留旧版 risk-paths' "$work/preview"
grep -q '^high docs/architecture.md$' .agent-kit/risk-paths
git diff --exit-code HEAD -- docs/architecture.md .gitlab/merge_request_templates/Default.md
grep -q '自定义规范' docs/code-standards.md
grep -q 'src/ledger' .agent-kit/risk-paths
grep -q '"Read"' .claude/settings.json
grep -q 'test -s AGENTS' scripts/smoke
grep -q 'test -f AGENTS' scripts/verify
scripts/verify
save upgraded
scripts/kit status --customizations > "$work/status"
grep -q '.agent-kit/risk-paths' "$work/status"
echo '  ✓ v0.4.0 换源预览、升级保留定制和命令'

# 此项目显式选择自适应后才允许原生分流。
scripts/kit set review_mode=adaptive
save adaptive
echo "docs/examples/" >> .agent-kit/review-exempt
echo '用户文档' > docs/guide.md
echo 'docs/guide.md' >> .agent-kit/ci-exempt
echo '@native' >> .agent-kit/ci-exempt
echo 'high src/other/*' >> .agent-kit/risk-paths.local
git add docs/guide.md
scripts/kit ci
grep -Fq 'regexp:' .gitlab/agent-kit.gitlab-ci.yml
scripts/kit rules > "$work/rules"
grep -Fq 'CI 白名单' "$work/rules"
echo '实际接入记录' >> docs/agent-kit-setup.md
save report
scripts/kit set review_mode=strict default_branch=main 'protected_branches=main dev_* release/*' --dry-run
clean
scripts/kit set review_mode=strict default_branch=main 'protected_branches=main dev_* release/*'
grep -q 实际接入记录 docs/agent-kit-setup.md
grep -q src/other .agent-kit/risk-paths.local
grep -Fxq docs/examples/ .agent-kit/review-exempt
grep -Fxq docs/guide.md .agent-kit/ci-exempt
grep -Fxq @native .agent-kit/ci-exempt
if grep -q 'regexp:' .gitlab/agent-kit.gitlab-ci.yml; then fail '严格模式仍在跳过 MR'; fi
scripts/kit ci --check
grep -q strict .agent-kit/branches.json
grep -Fq 'dev_[^\/]*' .gitlab/agent-kit.gitlab-ci.yml
grep -Fq 'release\/[^\/]*' .gitlab/agent-kit.gitlab-ci.yml
save rotate
git checkout -qb dev_1224
mkdir tests
echo 'assert True' >tests/test_core.py
save test
git checkout -qb feat/a
git rm -q tests/test_core.py
save feature
git remote add origin "$work/no-network"
for b in main dev_1224 feat/a; do git update-ref "refs/remotes/origin/$b" "$b"; done
git branch -q --set-upstream-to=origin/feat/a
reject '确认合并目标' scripts/risk
reject '不能是当前' scripts/kit target feat/a
reject '找不到' scripts/kit target dev_0000
scripts/kit target dev_1224
reject '删除了测试文件' scripts/risk --enforce
scripts/risk --base main --enforce
reject '确认合并目标' scripts/kit target --new
git checkout -qb feat/b
reject '确认合并目标' scripts/kit target
git checkout -q feat/a
[ "$(scripts/kit target)" = dev_1224 ]
scripts/kit target --clear
reject '确认合并目标' scripts/risk
mkdir -p src/other src/ledger
touch src/other/x src/ledger/y
save risk
scripts/risk --base HEAD~1 > "$work/risk"
grep -q '高风险路径：src/other/x' "$work/risk"
grep -q '高风险路径：src/ledger/y' "$work/risk"
echo '  ✓ 分支轮换、upstream、跨任务隔离、显式基线和新旧规则'

scripts/doctor --strict
for file in scripts/kit .agents/skills/ship/SKILL.md .agent-kit/risk-paths .agent-kit/risk-paths.local .agent-kit/ci-exempt .agent-kit/ci.py .gitlab/agent-kit.gitlab-ci.yml; do
  mv "$file" "$work/backup"
  reject '项失败' scripts/doctor --strict
  mv "$work/backup" "$file"
done
echo '{}' >.claude/settings.json
reject 'Stop hook' scripts/doctor
git restore .claude/settings.json
echo 'unknown foo' >>.agent-kit/risk-paths.local
reject '规则应为' scripts/doctor
git restore .agent-kit/risk-paths.local
touch .agent-kit/risk-paths.rej
reject '补丁残留' scripts/doctor
mv .agent-kit/risk-paths.rej "$work/reject"
scripts/doctor --strict
echo '  ✓ 缺失脚本、技能、规则、CI、Stop 配置和冲突残留'

(cd "$work/new" && echo '# 模板改了同一处' >> template/.agent-kit/risk-paths.jinja && save conflict)
reject '冲突' scripts/kit upgrade --ref HEAD
clean
(cd "$work/new" && git rm -q template/.agent-kit/risk-paths.jinja && save delete)
reject '拒绝删除项目定制' scripts/kit upgrade --ref HEAD
clean
# 允许删除定制后仍然要过副本自检，不能把缺少核心风险文件的升级当成成功。
reject '升级副本自检失败' scripts/kit upgrade --ref HEAD --allow-delete .agent-kit/risk-paths --dry-run
reject '升级副本自检失败' scripts/kit upgrade --ref HEAD --allow-delete .agent-kit/risk-paths
clean
echo '  ✓ 冲突和删除定制均在写回前拦截'
