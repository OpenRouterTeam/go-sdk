#!/usr/bin/env bash
# Runs before SDK generation.
#
# The generation action picks the branch it commits to by looking for an open
# pull request whose title starts with its own "chore: 🐝 Update SDK - ..." (or
# "Update Specs - ...")
# prefix, and then pushes to that pull request's head branch name in this
# repository. It does not check where the pull request comes from, so a pull
# request from a fork that copies the title and names its head branch "main"
# (or any other branch that exists here) would redirect the push.
#
# Only pull requests from this repository on a speakeasy-sdk-regen-* branch may
# hold that title while generation runs:
#   - fork pull requests with the title are closed with a comment
#   - same-repository pull requests with the title on any other branch fail the run
#
# Usage: GH_TOKEN=... scripts/guard-regen-prs.sh <owner/repo>
set -euo pipefail

REPO="${1:?usage: guard-regen-prs.sh <owner/repo>}"
REGEN_BRANCH_PREFIX="speakeasy-sdk-regen-"
# The title prefixes the generation action looks up in "pr" mode, with and
# without the emoji. It matches "<prefix><workflow name>" with a prefix check,
# so everything starting with these is treated as a regen pull request.
RESERVED_TITLE='^chore: (🐝 )?Update (SDK|Specs) - '

PRS=$(gh pr list --repo "$REPO" --state open --limit 1000 \
	--json number,title,headRefName,isCrossRepository)

FORKS=$(jq -r --arg t "$RESERVED_TITLE" '
	.[] | select((.title | test($t)) and .isCrossRepository) | .number
' <<<"$PRS")
SQUATTERS=$(jq -r --arg t "$RESERVED_TITLE" --arg p "$REGEN_BRANCH_PREFIX" '
	.[]
	| select((.title | test($t)) and (.isCrossRepository | not) and (.headRefName | startswith($p) | not))
	| "#\(.number) (\(.headRefName))"
' <<<"$PRS")

STATUS=0
for number in $FORKS; do
	echo "Closing fork pull request #$number: its title is reserved for automated SDK generation."
	if ! gh pr close "$number" --repo "$REPO" --comment 'Closing automatically: titles starting with "chore: Update SDK - " or "chore: Update Specs - " are reserved for this repository'"'"'s automated SDK generation pull requests. If this is a real contribution, please reopen it with a different title.'; then
		echo "::error::Could not close fork pull request #$number, refusing to generate while it is open."
		STATUS=1
	fi
done

if [ -n "$SQUATTERS" ]; then
	echo "::error::These pull requests use a title reserved for automated SDK generation but are not on a ${REGEN_BRANCH_PREFIX}* branch: $(paste -sd' ' <<<"$SQUATTERS"). Rename or close them, then re-run."
	STATUS=1
fi

if [ -z "$FORKS" ] && [ -z "$SQUATTERS" ]; then
	echo "No pull request is squatting the SDK generation title."
fi

exit "$STATUS"
