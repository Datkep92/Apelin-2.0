#!/bin/bash
# The numbers this device is judged by: the quick gate, the size of the tree,
# and how long the last CI run took. Prints six lines and exits 0 even when a
# measurement is missing, so it can wrap a session's first and last command.
set -u

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root" || exit 2

echo "machine: $(uname -n) $(uname -m) kernel $(uname -r)"

free_pages="$(vm_stat | awk '/Pages free/ {gsub(/\./, "", $3); print $3}')"
inactive_pages="$(vm_stat | awk '/Pages inactive/ {gsub(/\./, "", $3); print $3}')"
if [ -n "$free_pages" ]; then
	echo "memory: $((free_pages * 16384 / 1048576)) MB free, $((inactive_pages * 16384 / 1048576)) MB inactive"
else
	echo "memory: unmeasured"
fi

echo "disk free: $(df -h . | awk 'NR == 2 {print $4}')"

files="$(find Apelin Apelind Workers Packages/ApelinKit/Sources -name '*.swift' 2>/dev/null | wc -l | tr -d ' ')"
echo "swift files: $files"

start="$(date +%s)"
if bash Scripts/quick-check.sh --full >/tmp/loop-bench-check.log 2>&1; then
	echo "quick check: $(( $(date +%s) - start )) s, $(tail -1 /tmp/loop-bench-check.log)"
else
	echo "quick check: $(( $(date +%s) - start )) s, FAILED — see /tmp/loop-bench-check.log"
fi

if command -v gh >/dev/null 2>&1; then
	run="$(timeout 20 gh api 'repos/Datkep92/Apelin-2.0/actions/runs?per_page=10' \
		--jq '[.workflow_runs[] | select(.name == "CI")][0] | "\(.conclusion) \(.created_at) → \(.updated_at)"' 2>/dev/null)"
	echo "last CI: ${run:-unavailable}"
else
	echo "last CI: gh not installed"
fi
