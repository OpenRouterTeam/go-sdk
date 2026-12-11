#!/usr/bin/env bash
# Tests for guard-regen-prs.sh, using a stub `gh` so nothing touches GitHub.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin"
cat >"$TMP/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
"pr list") cat "$GH_STUB_PRS" ;;
"pr close")
	echo "$3" >>"$GH_STUB_CLOSED"
	exit "${GH_STUB_CLOSE_EXIT:-0}"
	;;
*) echo "unexpected gh call: $*" >&2 && exit 2 ;;
esac
STUB
chmod +x "$TMP/bin/gh"

FAILED=0
# run_case <name> <expected exit> <expected closed PR numbers> <prs json> [close exit]
run_case() {
	local name="$1" want_exit="$2" want_closed="$3" prs="$4" close_exit="${5:-0}"
	echo "$prs" >"$TMP/prs.json"
	: >"$TMP/closed"
	local got_exit=0
	PATH="$TMP/bin:$PATH" GH_STUB_PRS="$TMP/prs.json" GH_STUB_CLOSED="$TMP/closed" \
		GH_STUB_CLOSE_EXIT="$close_exit" "$ROOT/guard-regen-prs.sh" owner/repo >"$TMP/out" 2>&1 || got_exit=$?
	local got_closed
	got_closed=$(paste -sd' ' "$TMP/closed")
	if [ "$got_exit" = "$want_exit" ] && [ "$got_closed" = "$want_closed" ]; then
		echo "ok   - $name"
	else
		echo "FAIL - $name: exit $got_exit (want $want_exit), closed '$got_closed' (want '$want_closed')"
		sed 's/^/       /' "$TMP/out"
		FAILED=1
	fi
}

REGEN='{"number":1,"title":"chore: 🐝 Update SDK - Generate SDK 0.9.181","headRefName":"speakeasy-sdk-regen-1796545439","isCrossRepository":false}'
OTHER='{"number":2,"title":"fix: something unrelated","headRefName":"main","isCrossRepository":true}'

run_case "no open pull requests" 0 "" '[]'
run_case "genuine regen pull request and unrelated fork pull request are left alone" 0 "" "[$REGEN,$OTHER]"
run_case "fork pull request with the reserved title and head branch main is closed" 0 "7" \
	"[{\"number\":7,\"title\":\"chore: 🐝 Update SDK - Generate SDK 9.9.9\",\"headRefName\":\"main\",\"isCrossRepository\":true},$REGEN]"
run_case "fork pull request copying the regen branch name is closed" 0 "8" \
	'[{"number":8,"title":"chore: 🐝 Update SDK - Generate SDK (spec change merged) 1.0.0","headRefName":"speakeasy-sdk-regen-1","isCrossRepository":true}]'
run_case "legacy title without the emoji is closed" 0 "9" \
	'[{"number":9,"title":"chore: Update SDK - Generate SDK","headRefName":"main","isCrossRepository":true}]'
run_case "specs titles are closed" 0 "10 11" \
	'[{"number":10,"title":"chore: 🐝 Update Specs - Generate SDK","headRefName":"main","isCrossRepository":true},{"number":11,"title":"chore: Update Specs - Generate SDK","headRefName":"dev","isCrossRepository":true}]'
run_case "fails when a fork pull request cannot be closed" 1 "12" \
	'[{"number":12,"title":"chore: 🐝 Update SDK - Generate SDK","headRefName":"main","isCrossRepository":true}]' 1
run_case "same-repository pull request on another branch fails without closing" 1 "" \
	'[{"number":13,"title":"chore: 🐝 Update SDK - Generate SDK","headRefName":"some-feature","isCrossRepository":false}]'
run_case "lookalike titles the action never matches are left alone" 0 "" \
	'[{"number":14,"title":"chore: Update SDK dependencies","headRefName":"main","isCrossRepository":true},{"number":15,"title":"chore: Update SDK docs typo","headRefName":"docs-fix","isCrossRepository":false},{"number":16,"title":"chore: 🐝 Suggest OpenAPI changes - Generate SDK","headRefName":"main","isCrossRepository":true}]'
run_case "fork and same-repository squatters are both handled in one run" 1 "17" \
	'[{"number":17,"title":"chore: 🐝 Update SDK - Generate SDK","headRefName":"main","isCrossRepository":true},{"number":18,"title":"chore: Update SDK - Generate SDK","headRefName":"other","isCrossRepository":false}]'

exit "$FAILED"
