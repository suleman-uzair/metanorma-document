#!/usr/bin/env bash
# Checks out both engines and installs the three gem sets.
set -euo pipefail
cd "$(dirname "$0")/../.."
# Merges the open fix pull requests of fixes.txt, at the commits listed there. Nothing is pushed.
merge_fixes() { # repository directory base number=sha...
  local repo=$1 dir=$2 base=$3 pr
  shift 3
  [ -d "$dir" ] || git clone -q "https://github.com/metanorma/$repo" "$dir"
  (
    cd "$dir"
    git checkout -qf "$base"
    echo "$repo: base $base"
    for pr in "$@"; do
      git fetch -q origin "${pr#*=}"
      git -c user.name=content-check -c user.email=content-check@invalid merge -q --no-edit "${pr#*=}" || {
        echo "::error::merge conflict: $repo#${pr%=*} (${pr#*=}) in: $(git diff --name-only --diff-filter=U | tr '\n' ' ')"
        exit 1
      }
      echo "$repo: merged #${pr%=*} ${pr#*=}"
    done
  )
}
while read -r repo base prs <&3; do
  case "$repo" in "" | \#*) continue ;; esac
  dir="fixes/$repo"
  if [ "$repo" = metanorma-document ]; then dir=engine base=$AFTER_REF; fi
  # shellcheck disable=SC2086 # one argument per pull request
  merge_fixes "$repo" "$dir" "$base" $prs
done 3< .github/content-check/fixes.txt
[ -d engine-before ] || (cd engine && git worktree add -q --detach ../engine-before "$BEFORE_REF")
# The pinned flavor gems predate the newer XML library floor; only the floor changes, not the code.
sed -i.bak 's/"moxml", "~> 0\.6\.55"/"moxml", "~> 0.6"/' engine/*.gemspec
# The new bundle takes the merged gems. The oiml flavor moved from metanorma-taste into metanorma-oiml.
for name in metanorma metanorma-iso metanorma-oiml metanorma-ieee; do
  sed -i.bak "s|^gem \"$name\", .*|gem \"$name\", path: \"../fixes/$name\"|" engine/Gemfile
done
for bundle in new legacy30 legacy25; do
  BUNDLE_GEMFILE="$PWD/.github/content-check/$bundle/Gemfile" bundle install --jobs 4 --retry 3
done
