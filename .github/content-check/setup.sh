#!/usr/bin/env bash
# Checks out both engines and installs the three gem sets.
set -euo pipefail
cd "$(dirname "$0")/../.."
[ -d engine ] || git clone -q https://github.com/metanorma/metanorma-document engine
(cd engine && git checkout -qf "$AFTER_REF")
# Open performance PR metanorma-document#398, part of the "after" engine only.
(cd engine && git fetch -q origin pull/398/head &&
  git -c user.name=content-check -c user.email=content-check@invalid merge -q --no-edit "$PERF_398")
[ -d engine-before ] || (cd engine && git worktree add -q --detach ../engine-before "$BEFORE_REF")
# The pinned flavor gems predate the newer XML library floor; only the floor changes, not the code.
sed -i.bak 's/"moxml", "~> 0\.6\.55"/"moxml", "~> 0.6"/' engine/*.gemspec
for bundle in new legacy30 legacy25; do
  BUNDLE_GEMFILE="$PWD/.github/content-check/$bundle/Gemfile" bundle install --jobs 4 --retry 3
done
