#!/usr/bin/env bash
# Stop hook（Claude Code 和 Factory Droid 共用，输入格式相同）：agent 想结束这一轮时，如果代码有变化，先跑 scripts/check。
# 不通过就把失败输出喂回给 agent（exit 2），让它继续修。
# - 没有改动（纯问答、只读，且没有不在主干上的提交）时不跑
# - 同一份代码已经通过过一次就不重复跑
# - 已经因为这个 hook 继续过一次（stop_hook_active）就放行，避免死循环；最终判定在 CI
set -uo pipefail
input=$(cat)
cd "$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
# 每次触发记一行，方便确认 hook 真的在跑：.git/agent-kit-hooks.log
event=$(grep -oE '"hook_event_name" *: *"[A-Za-z]+"' <<<"$input" | grep -oE '[A-Za-z]+"$' | tr -d '"')
agent=$(grep -oE '"agent_type" *: *"[^"]+"' <<<"$input" | sed 's/.*: *"//; s/"$//')
log="$(git rev-parse --git-dir)/agent-kit-hooks.log"
# 先存 $?：后面的 $(date) 会把它覆盖成 0
trap 'rc=$?; echo "$(date "+%F %T") ${event:-?}${agent:+($agent)} exit=$rc" >> "$log"' EXIT
grep -qE '"stop_hook_active" *: *true' <<<"$input" && exit 0

state="$(git rev-parse --git-dir)/agent-kit-last-check"
fingerprint=$( { git rev-parse HEAD; git diff HEAD; git ls-files --others --exclude-standard; } 2>/dev/null | md5sum | cut -c1-16)
[ -f "$state" ] && [ "$(cat "$state")" = "$fingerprint" ] && exit 0

# 没有任何改动（工作区干净，且没有不在主干上的提交）→ 不跑
base=$(git rev-parse -q --verify origin/HEAD || git rev-parse -q --verify origin/main || git rev-parse -q --verify main || true)
if git diff --quiet HEAD 2>/dev/null && [ -z "$(git ls-files --others --exclude-standard)" ]; then
  if [ -z "$base" ] || [ "$(git merge-base HEAD "$base" 2>/dev/null)" = "$(git rev-parse HEAD)" ]; then
    exit 0
  fi
fi

out=$(scripts/check 2>&1); rc=$?
if [ $rc -eq 0 ]; then
  echo "$fingerprint" > "$state"
  exit 0
fi
{
  echo "scripts/check 没有通过，先修好再结束（如果确实无法修复，说明原因和已尝试的方法）："
  tail -40 <<<"$out"
} >&2
exit 2
