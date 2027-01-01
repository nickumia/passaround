#!/usr/bin/env bash
# Rewrites api/requirements.lock from api/requirements.txt: exact versions,
# with checksums. Run after changing requirements.txt, then read the diff.
# Needs uv (https://docs.astral.sh/uv/).
set -euo pipefail
cd "$(dirname "$0")/../api"
{ echo "# Made from requirements.txt by scripts/lock.sh. Don't edit by hand."
  uv pip compile --quiet --upgrade --no-header --generate-hashes --universal --python-version 3.12 requirements.txt
} > requirements.lock.new
mv requirements.lock.new requirements.lock
echo "locked api/requirements.lock"
