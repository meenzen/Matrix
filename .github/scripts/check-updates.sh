#!/usr/bin/env bash
# Checks for new matrix-rust-sdk releases and uniffi-bindgen-cs releases, used by the update check workflow:
#
#   GH_TOKEN=... .github/scripts/check-updates.sh
#   DRY_RUN=1 .github/scripts/check-updates.sh  # prints the issues instead of creating them
#
# Keeps one open issue per topic up to date instead of creating a new one for every release, and closes it once the
# repository is up to date. The issues are found by a marker comment in their body.
#
# matrix-rust-sdk has two kinds of releases, the one with the newest commit is the update target:
#   - `matrix-sdk-ffi-X.Y.Z` tags: the regular releases, including security releases
#   - `matrix-sdk-ffi/YYYYMMDD` tags: snapshots for out-of-band changes needed by the Element X apps, sometimes only a
#     branch of that name exists
# Updating needs a uniffi-bindgen-cs built for the same uniffi minor version, see RELEASING.md.

set -euo pipefail

SDK_REPO=matrix-org/matrix-rust-sdk
BINDGEN_REPO=NordSecurity/uniffi-bindgen-cs
SDK_MARKER="<!-- check-updates: matrix-rust-sdk -->"
BINDGEN_MARKER="<!-- check-updates: uniffi-bindgen-cs -->"
REPO=${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}
ASSIGNEE=${GITHUB_REPOSITORY_OWNER:-${REPO%%/*}}

CURRENT_SDK=$(sed -nE 's#.*<MatrixSdkFfiTag>(.+)</MatrixSdkFfiTag>.*#\1#p' Directory.Build.props)
BINDGEN_VERSION=$(sed -nE 's/.*UNIFFI_BINDGEN_CS_VERSION = "(.+)";/\1/p' devenv.nix)
BINDGEN_REV=$(sed -nE 's/.*UNIFFI_BINDGEN_CS_REV = "(.+)";/\1/p' devenv.nix)
BINDGEN_UNIFFI=$(sed -nE 's/.*UNIFFI_RS_VERSION = "(.+)";/\1/p' devenv.nix)

# 0.32.1 -> 0.32
minor() {
  echo "$1" | cut -d. -f1,2
}

# true if version $1 is newer than $2 (version sort)
newer() {
  [[ "$1" != "$2" && "$(printf '%s\n' "$1" "$2" | sort -V | tail -n 1)" == "$1" ]]
}

# commit date (UTC, ISO 8601, sorts as text) and hash of a matrix-rust-sdk ref, separated by a space
sdk_commit() {
  gh api "repos/$SDK_REPO/commits/$1" --jq '.commit.committer.date + " " + .sha'
}

# uniffi version of a matrix-rust-sdk ref
sdk_uniffi() {
  curl -fsSL --proto '=https' --tlsv1.2 "https://raw.githubusercontent.com/$SDK_REPO/$1/Cargo.toml" |
    sed -nE 's/^uniffi = .*version = "([0-9.]+)".*/\1/p'
}

# creates or updates the open issue with the marker $1, does nothing if title and body are unchanged. New issues are
# assigned to the repository owner and changes are announced with the comment $4, editing an issue doesn't notify anyone.
upsert_issue() {
  local marker=$1 title=$2 body="$3

$1" comment=$4
  if [[ -n "${DRY_RUN:-}" ]]; then
    printf '=> Would create or update issue "%s" (assigned to %s, comment on update: "%s"):\n\n%s\n\n' \
      "$title" "$ASSIGNEE" "$comment" "$body"
    return
  fi
  local issue
  issue=$(gh issue list --state open --limit 100 --json number,title,body |
    jq -c --arg marker "$marker" 'map(select(.body | contains($marker))) | first // empty')
  if [[ -z "$issue" ]]; then
    echo "=> Creating issue \"$title\""
    gh issue create --title "$title" --body "$body" --assignee "$ASSIGNEE"
  elif [[ "$(jq -r .title <<<"$issue")" != "$title" || "$(jq -r .body <<<"$issue")" != "$body" ]]; then
    echo "=> Updating issue #$(jq -r .number <<<"$issue") \"$title\""
    gh issue edit "$(jq -r .number <<<"$issue")" --title "$title" --body "$body"
    gh issue comment "$(jq -r .number <<<"$issue")" --body "$comment"
  else
    echo "=> Issue #$(jq -r .number <<<"$issue") \"$title\" is up to date"
  fi
}

# closes the open issue with the marker $1, if there is one
close_issue() {
  local marker=$1 comment=$2
  if [[ -n "${DRY_RUN:-}" ]]; then
    echo "=> Would close the open issue with $marker: $comment"
    return
  fi
  local number
  number=$(gh issue list --state open --limit 100 --json number,body |
    jq -r --arg marker "$marker" 'map(select(.body | contains($marker))) | first | .number // empty')
  if [[ -n "$number" ]]; then
    echo "=> Closing issue #$number"
    gh issue close "$number" --comment "$comment"
  fi
}

echo "=> Current: matrix-rust-sdk $CURRENT_SDK, uniffi-bindgen-cs $BINDGEN_VERSION${BINDGEN_REV:+ ($BINDGEN_REV)} for uniffi $BINDGEN_UNIFFI"

# latest uniffi-bindgen-cs release, tags are named vX.Y.Z+vA.B.C (A.B.C is the uniffi version)
BINDGEN_TAGS=$(git ls-remote --tags "https://github.com/$BINDGEN_REPO")
LATEST_BINDGEN_TAG=$(echo "$BINDGEN_TAGS" |
  awk '{ print $2 }' | grep -v '\^{}$' | sed 's#refs/tags/##' | grep -E '^v[0-9.]+\+v[0-9.]+$' | sort -V | tail -n 1)
# commit of the release, annotated tags are followed by a peeled ^{} entry with the commit
LATEST_BINDGEN_COMMIT=$(echo "$BINDGEN_TAGS" |
  awk -v ref="refs/tags/$LATEST_BINDGEN_TAG" '$2 == ref || $2 == ref "^{}" { commit = $1 } END { print commit }')
LATEST_BINDGEN=$(echo "$LATEST_BINDGEN_TAG" | sed -E 's/^v([0-9.]+)\+v([0-9.]+)$/\1/')
LATEST_BINDGEN_UNIFFI=$(echo "$LATEST_BINDGEN_TAG" | sed -E 's/^v([0-9.]+)\+v([0-9.]+)$/\2/')
echo "=> Latest uniffi-bindgen-cs release: $LATEST_BINDGEN_TAG"

# latest matrix-rust-sdk release (tags) and snapshot (tags and branches). Only the highest version of each kind is a
# candidate, a patch release of an older version can have a newer commit than the latest release.
SDK_REFS=$(git ls-remote --tags --heads "https://github.com/$SDK_REPO" 'matrix-sdk-ffi-[0-9]*' 'matrix-sdk-ffi/*' |
  awk '{ print $2 }' | grep -v '\^{}$')
LATEST_RELEASE=$(echo "$SDK_REFS" | sed -nE 's#^refs/tags/(matrix-sdk-ffi-[0-9]+\.[0-9]+\.[0-9]+)$#\1#p' | sort -V | tail -n 1)
LATEST_SNAPSHOT=$(echo "$SDK_REFS" | sed -nE 's#^refs/(tags|heads)/(matrix-sdk-ffi/.+)$#\2#p' | sort -V | tail -n 1)
if [[ -z "$LATEST_RELEASE" || -z "$LATEST_SNAPSHOT" ]]; then
  echo "error: no matrix-sdk-ffi-X.Y.Z or matrix-sdk-ffi/* refs found in $SDK_REPO, did the naming change?" >&2
  exit 1
fi

read -r CURRENT_SDK_DATE CURRENT_SDK_COMMIT <<<"$(sdk_commit "$CURRENT_SDK")"
read -r RELEASE_DATE RELEASE_COMMIT <<<"$(sdk_commit "$LATEST_RELEASE")"
read -r SNAPSHOT_DATE SNAPSHOT_COMMIT <<<"$(sdk_commit "$LATEST_SNAPSHOT")"
# read hides failures of sdk_commit from set -e
if [[ -z "$CURRENT_SDK_COMMIT" || -z "$RELEASE_COMMIT" || -z "$SNAPSHOT_COMMIT" ]]; then
  echo "error: could not get the commits of $CURRENT_SDK, $LATEST_RELEASE and $LATEST_SNAPSHOT" >&2
  exit 1
fi
echo "=> Latest matrix-rust-sdk release: $LATEST_RELEASE ($RELEASE_DATE), snapshot: $LATEST_SNAPSHOT ($SNAPSHOT_DATE)"

# the newest commit is the target
if [[ "$SNAPSHOT_DATE" > "$RELEASE_DATE" ]]; then
  LATEST_SDK=$LATEST_SNAPSHOT LATEST_SDK_DATE=$SNAPSHOT_DATE LATEST_SDK_COMMIT=$SNAPSHOT_COMMIT
else
  LATEST_SDK=$LATEST_RELEASE LATEST_SDK_DATE=$RELEASE_DATE LATEST_SDK_COMMIT=$RELEASE_COMMIT
fi
if echo "$SDK_REFS" | grep -qxF "refs/tags/$LATEST_SDK"; then
  LATEST_SDK_KIND=tag
else
  LATEST_SDK_KIND="branch, not tagged yet"
fi
echo "=> Update target: $LATEST_SDK ($LATEST_SDK_KIND)"

# different commits can have the same date: matrix-sdk-ffi-0.20.1 and matrix-sdk-ffi-0.21.0 do
if [[ "$LATEST_SDK_COMMIT" != "$CURRENT_SDK_COMMIT" && ! "$LATEST_SDK_DATE" < "$CURRENT_SDK_DATE" ]]; then
  CURRENT_SDK_UNIFFI=$(sdk_uniffi "$CURRENT_SDK")
  LATEST_SDK_UNIFFI=$(sdk_uniffi "$LATEST_SDK")

  if [[ "$(minor "$LATEST_SDK_UNIFFI")" == "$(minor "$BINDGEN_UNIFFI")" ]]; then
    COMPATIBILITY="✅ The configured uniffi-bindgen-cs supports uniffi $(minor "$LATEST_SDK_UNIFFI")."
  elif [[ "$(minor "$LATEST_SDK_UNIFFI")" == "$(minor "$LATEST_BINDGEN_UNIFFI")" ]]; then
    COMPATIBILITY="⚠️ Needs the latest uniffi-bindgen-cs release \`$LATEST_BINDGEN_TAG\` for uniffi $(minor "$LATEST_SDK_UNIFFI"), update it in \`devenv.nix\`."
  else
    COMPATIBILITY="❌ The latest uniffi-bindgen-cs release does not support uniffi $(minor "$LATEST_SDK_UNIFFI") yet (latest: \`$LATEST_BINDGEN_TAG\`). Check its [pull requests](https://github.com/$BINDGEN_REPO/pulls) for an upgrade that can be built from a commit."
  fi

  TAG_NOTE=""
  if [[ "$LATEST_SDK_KIND" != tag ]]; then
    TAG_NOTE="

\`$LATEST_SDK\` is only a branch so far, \`scripts/check-sdk-version.sh\` requires a tag."
  fi

  upsert_issue "$SDK_MARKER" "Update matrix-rust-sdk to $LATEST_SDK" "$(
    cat <<BODY
A newer matrix-rust-sdk release is available.

| | matrix-rust-sdk | commit date | uniffi |
|---|---|---|---|
| current | [\`$CURRENT_SDK\`](https://github.com/$SDK_REPO/tree/$CURRENT_SDK) | ${CURRENT_SDK_DATE%T*} | $CURRENT_SDK_UNIFFI |
| latest | [\`$LATEST_SDK\`](https://github.com/$SDK_REPO/tree/$LATEST_SDK) ($LATEST_SDK_KIND) | ${LATEST_SDK_DATE%T*} | $LATEST_SDK_UNIFFI |

$COMPATIBILITY$TAG_NOTE

- [Changes](https://github.com/$SDK_REPO/compare/$CURRENT_SDK...$LATEST_SDK)
- [matrix-sdk-ffi changelog](https://github.com/$SDK_REPO/blob/$LATEST_SDK/bindings/matrix-sdk-ffi/CHANGELOG.md)
- [Security advisories](https://github.com/$SDK_REPO/security/advisories)
- Update steps: [RELEASING.md](https://github.com/$REPO/blob/main/RELEASING.md#updating-matrix-rust-sdk)

This issue is updated by the [update check workflow](https://github.com/$REPO/actions/workflows/check-updates.yml).
BODY
  )" "Updated for \`$LATEST_SDK\` ($LATEST_SDK_KIND, uniffi $LATEST_SDK_UNIFFI): $COMPATIBILITY"
else
  close_issue "$SDK_MARKER" "matrix-rust-sdk is up to date ($CURRENT_SDK)."
fi

# a newer release (or one for a newer uniffi), or a release of the version that is currently built from a commit. A
# revision that is the commit of the release only adds patches the release doesn't contain yet.
if newer "$LATEST_BINDGEN" "$BINDGEN_VERSION" || newer "$LATEST_BINDGEN_UNIFFI" "$BINDGEN_UNIFFI" ||
  [[ -n "$BINDGEN_REV" && "$LATEST_BINDGEN" == "$BINDGEN_VERSION" && "$BINDGEN_REV" != "$LATEST_BINDGEN_COMMIT" ]]; then
  if [[ -n "$BINDGEN_REV" ]]; then
    CONFIGURED="\`$BINDGEN_VERSION\`, built from [\`${BINDGEN_REV:0:9}\`](https://github.com/$BINDGEN_REPO/commit/$BINDGEN_REV) with the patches in \`patches/uniffi-bindgen-cs\`"
  else
    CONFIGURED="\`v$BINDGEN_VERSION+v$BINDGEN_UNIFFI\`"
  fi
  upsert_issue "$BINDGEN_MARKER" "Update uniffi-bindgen-cs to $LATEST_BINDGEN_TAG" "$(
    cat <<BODY
A new uniffi-bindgen-cs release is available: [\`$LATEST_BINDGEN_TAG\`](https://github.com/$BINDGEN_REPO/releases/tag/$LATEST_BINDGEN_TAG) for uniffi $LATEST_BINDGEN_UNIFFI.

Configured in \`devenv.nix\`: $CONFIGURED for uniffi $BINDGEN_UNIFFI.

It has to match the uniffi version of matrix-rust-sdk (\`$CURRENT_SDK\`, latest \`$LATEST_SDK\`), usually it's updated together with matrix-rust-sdk. Remove the patches that are included in the release.

- [Changelog](https://github.com/$BINDGEN_REPO/blob/main/CHANGELOG.md)
- Update steps: [RELEASING.md](https://github.com/$REPO/blob/main/RELEASING.md#updating-matrix-rust-sdk)

This issue is updated by the [update check workflow](https://github.com/$REPO/actions/workflows/check-updates.yml).
BODY
  )" "Updated for \`$LATEST_BINDGEN_TAG\`."
else
  close_issue "$BINDGEN_MARKER" "uniffi-bindgen-cs is up to date ($BINDGEN_VERSION)."
fi
