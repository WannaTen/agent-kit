#!/usr/bin/env bash
# 只在临时项目复现故障。对照同一误改，验证何时补强、何时保留原有检查。
set -euo pipefail
kit=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
trap 'echo "失败于第 $LINENO 行" >&2' ERR

project() {
  local dst=$1; shift
  copier copy -q --trust --defaults --vcs-ref HEAD "$@" "$kit" "$work/$dst"
  cd "$work/$dst"
  if [ ! -d .git ]; then git init -qb main; fi
  git config core.hooksPath .githooks
}

save() { git add -A; git commit -qm "$1"; }

caught() {
  if scripts/verify >"$work/out" 2>&1; then echo "漏掉故障 $1"; exit 1; fi
  grep -Fq "$1" "$work/out" || { cat "$work/out"; exit 1; }
}

# 多人、多包项目。已有单测只验证共享包，旧导出入口自行解释了配置。
project team -d stack=node -d team_mode=true -d 'owners=@qa' -d use_trellis=true \
  -d vcs=gitlab -d review_mode=strict
spec=.trellis/spec/project/architecture.md
echo '共享包决定配置缺省值，所有入口都应尊重显式 false。' >"$spec"
mkdir -p packages/settings apps/export
cat >package.json <<'EOF'
{"private":true,"scripts":{"test":"node --test packages/settings/settings.test.js"}}
EOF
echo 'module.exports = data => data.enabled ?? true' >packages/settings/index.js
cat >packages/settings/settings.test.js <<'EOF'
const assert = require('node:assert/strict')
const enabled = require('./index')
assert.equal(enabled({}), true)
assert.equal(enabled({ enabled: false }), false)
EOF
cat >apps/export/cli.js <<'EOF'
const enabled = require('../../packages/settings')
console.log(enabled(JSON.parse(process.argv[2])))
EOF
cat >scripts/smoke <<'EOF'
#!/usr/bin/env bash
set -eu
test "$(node apps/export/cli.js '{}')" = true
EOF
save baseline
base=$(git rev-parse HEAD)
grep -q 'Node 项目' docs/agent-kit.md
grep -q '跨模块或多人协作' docs/agent-kit.md
grep -q '原 Trellis 任务' docs/agent-kit.md
scripts/verify
# 故意绕过共享包的决策。先证实用户可见的故障和原检查的漏检。
mistake() { echo 'console.log(JSON.parse(process.argv[2]).enabled || true)' >apps/export/cli.js; }
mistake
test "$(node apps/export/cli.js '{"enabled":false}')" = true
scripts/verify
git restore apps/export/cli.js
cat >>scripts/smoke <<'EOF'
test "$(node apps/export/cli.js '{"enabled":false}')" = false || { echo "导出未尊重显式配置"; exit 1; }
EOF
save strengthen
scripts/verify
mistake
caught '导出未尊重显式配置'
git restore apps/export/cli.js
scripts/verify
scripts/kit align audit "$base" >"$work/after"
grep -Fq "$base" "$work/after"
grep -q '修改 1 项.*scripts/smoke' "$work/after"
grep -q 'settings.test.js' "$work/after"
grep -q '未运行测试' "$work/after"
git diff --exit-code "$base" -- "$spec" packages apps .agent-kit/branches.json
test -z "$(git status --porcelain)"
echo '  ✓ 多人 Node 项目在原 smoke 中补强，实际反例从漏检到拦截，规范和共享契约保留'

# 单人、自定义构建。已有更严格的兼容性测试，按原样保留。
project cli -d stack=other -d use_trellis=false -d build_cmd='bash build.sh' \
  -d test_cmd='bash tests/compat.test.sh'
echo '新包必须继续提供旧客户端入口。' >docs/architecture.md
mkdir -p tests
echo ready >current
cat >build.sh <<'EOF'
set -eu
mkdir -p dist
cp current dist/current
cp current dist/legacy
EOF
cat >tests/compat.test.sh <<'EOF'
cmp current dist/legacy || { echo "旧客户端入口不兼容"; exit 1; }
EOF
printf '#!/bin/sh\ntest "$(cat dist/current)" = ready\n' >scripts/smoke
echo 'dist/' >>.gitignore
save baseline
grep -q '自定义构建' docs/agent-kit.md
grep -q '单人项目' docs/agent-kit.md
scripts/verify
# 清空上次的隔离构建产物，避免旧文件掩盖问题。
mv dist "$work/first"
sed -i '/dist\/legacy/d' build.sh
caught '旧客户端入口不兼容'
scripts/smoke
git restore build.sh
mv dist "$work/broken"
scripts/verify
scripts/kit align audit >"$work/existing"
grep -q 'compat.test.sh' "$work/existing"
test ! -e .agent-kit/alignment.json
test -z "$(git status --porcelain)"
echo '  ✓ 单人自定义构建的原兼容性检查已能发现故障，恢复后通过，项目无改动'
