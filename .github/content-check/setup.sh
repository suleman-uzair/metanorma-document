#!/usr/bin/env bash
# Checks out both engines and installs the three gem sets.
set -euo pipefail
cd "$(dirname "$0")/../.."
[ -d engine ] || git clone -q https://github.com/metanorma/metanorma-document engine
(cd engine && git checkout -qf "$AFTER_REF")
# Open fixes, part of the "after" engine only: metanorma-document#437 (R4) and #436 (R6).
(cd engine && for branch in fix/r4-footnote-in-sourcecode fix/references-sourcecode; do
  git fetch -q origin "$branch" &&
  git -c user.name=content-check -c user.email=content-check@invalid merge -q --no-edit FETCH_HEAD || exit 1
done)
[ -d engine-before ] || (cd engine && git worktree add -q --detach ../engine-before "$BEFORE_REF")
# The pinned flavor gems predate the newer XML library floor; only the floor changes, not the code.
sed -i.bak 's/"moxml", "~> 0\.6\.55"/"moxml", "~> 0.6"/' engine/*.gemspec
# metanorma#1786 (R6) is not released, so the new bundle takes its branch.
# The oiml flavor moved from metanorma-taste into metanorma-oiml main, not yet released.
sed -i.bak -e 's|^gem "metanorma", .*|gem "metanorma", github: "metanorma/metanorma", branch: "fix/references-sourcecode"|' \
  -e 's|^gem "metanorma-iso", .*|gem "metanorma-iso", github: "metanorma/metanorma-iso", branch: "main"|' \
  -e 's|^gem "metanorma-oiml", .*|gem "metanorma-oiml", github: "metanorma/metanorma-oiml", branch: "main"|' engine/Gemfile
for bundle in new legacy30 legacy25; do
  BUNDLE_GEMFILE="$PWD/.github/content-check/$bundle/Gemfile" bundle install --jobs 4 --retry 3
done
