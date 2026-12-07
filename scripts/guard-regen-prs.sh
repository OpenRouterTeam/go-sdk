#!/usr/bin/env bash
# Runs before SDK generation.
#
# The generation action picks the branch it commits to by looking for an open
# pull request whose title starts with its own "chore: 🐝 Update SDK - ..."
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
# Every title prefix the generation action matches on, with and without the emoji.
RESERVED_TITLE='^chore: (🐝 )?(Update SDK|Update Specs|Suggest OpenAPI changes)'

PRS=$(gh pr list --repo "$REPO" --state open --limit 1000 \
	--json number,title,headRefName,isCrossRepository)

OFFENDERS=$(jq -c --arg title "$RESERVED_TITLE" --arg prefix "$REGEN_BRANCH_PREFIX" '
	.[]
	| select(.title | test($title))
	| select(.isCrossRepository or (.headRefName | startswith($prefix) | not))
' <<<"$PRS")

if [ -z "$OFFENDERS" ]; then
	echo "No pull request is squatting the SDK generation title."
	exit 0
fi

STATUS=0
while IFS= read -r pr; do
	number=$(jq -r '.number' <<<"$pr")
	branch=$(jq -r '.headRefName' <<<"$pr")
	if [ "$(jq -r '.isCrossRepository' <<<"$pr")" = "true" ]; then
		echo "Closing fork pull request #$number (head branch '$branch'): its title is reserved for automated SDK generation."
		if ! gh pr close "$number" --repo "$REPO" --comment "Closing automatically: titles starting with \"chore: Update SDK\" are reserved for this repository's automated SDK generation pull requests. If this is a real contribution, please reopen it with a different title."; then
			echo "::error::Could not close fork pull request #$number, refusing to generate while it is open."
			STATUS=1
		fi
	else
		echo "::error::Pull request #$number (head branch '$branch') uses the title reserved for automated SDK generation but is not on a ${REGEN_BRANCH_PREFIX}* branch. Rename or close it, then re-run."
		STATUS=1
	fi
done <<<"$OFFENDERS"

exit "$STATUS"
