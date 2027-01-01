#!/usr/bin/env bash
# Opens a PR in nickumia/world that moves its Passaround pin to $TAG: the
# package in package.json and its lock, the Terraform module ref, and the
# layer's requirements. Run by .github/workflows/release.yml from the repo
# root. Needs PASSAROUND_SYNC_TOKEN (contents and pull requests, write, on world);
# without it, it says so and does nothing.
set -euo pipefail
: "${TAG:?set TAG, e.g. v0.1.1}"
if [ -z "${PASSAROUND_SYNC_TOKEN:-}" ]; then
  echo "::notice::No PASSAROUND_SYNC_TOKEN secret yet, so no PR into world for $TAG. The release went out."
  exit 0
fi

here=$(pwd)
branch="passaround/$TAG"
work=$(mktemp -d)
git clone --quiet --depth 1 "https://x-access-token:${PASSAROUND_SYNC_TOKEN}@github.com/nickumia/world.git" "$work/world"
cd "$work/world"

if git ls-remote --exit-code --heads origin "$branch" >/dev/null; then
  echo "world already has a branch for $TAG; nothing to do."
  exit 0
fi
git checkout --quiet -b "$branch"

# The pages: package.json and its lock. Naming the package makes npm fetch
# the tag again; a bare install keeps the old commit when the version matches.
npm install --package-lock-only --ignore-scripts --no-audit --no-fund --loglevel=error \
  "passaround@github:nickumia/passaround#$TAG"
# npm rewrites package.json; put world's one-line "engines" back.
node -e '
  const fs = require("fs");
  const s = fs.readFileSync("package.json", "utf8")
    .replace(/"engines": \{\n\s+"node": "([^"]+)"\n\s+\}/, "\"engines\": { \"node\": \"$1\" }");
  fs.writeFileSync("package.json", s);'

# The lambda: the module ref, and the layer's packages, kept to Passaround's.
sed -i -E "s#(passaround\.git//infra\?ref=)[^\"]+#\1$TAG#" infra/passaround/main.tf
cp "$here/api/requirements.lock" infra/passaround/requirements.lock
{ grep '^#' infra/passaround/requirements.txt; grep -v '^#' "$here/api/requirements.txt" | grep -v '^\s*$'; } > requirements.new
mv requirements.new infra/passaround/requirements.txt

if git diff --quiet; then
  echo "world is already on $TAG."
  exit 0
fi

git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
  commit --quiet -am "chore(passaround): update to $TAG

Passaround $TAG: https://github.com/nickumia/passaround/releases/tag/$TAG

Co-authored-by: nickumia <10157100+nickumia@users.noreply.github.com>"
git push --quiet origin "$branch"

GH_TOKEN="$PASSAROUND_SYNC_TOKEN" gh pr create --repo nickumia/world --base main --head "$branch" \
  --title "chore(passaround): update to $TAG" \
  --body "Passaround has a new release, [$TAG](https://github.com/nickumia/passaround/releases/tag/$TAG). This moves world's pin to it: \`package.json\` and its lock, the Terraform module ref in \`infra/passaround/main.tf\`, and the layer's requirements.

Check the Terraform plan before merging. An older Passaround PR that is still open can be closed: this one replaces it.

Opened by Passaround's release workflow."
