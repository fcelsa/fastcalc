#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${ROOT_DIR}"

if [ "$#" -lt 1 ]; then
  echo "Usage: $0 vX.Y.Z" >&2
  exit 1
fi

TAG="$1"
if [[ ! "${TAG}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]]; then
  echo "Invalid release tag '${TAG}'. Expected vX.Y.Z, optionally with a pre-release suffix." >&2
  exit 1
fi

APP_VERSION="${TAG#v}"

PUBLISH_ONLY=0

if ! command -v swift >/dev/null 2>&1; then
  echo "swift not found in PATH — cannot prepare a release." >&2
  exit 1
fi

if [[ -n "$(git status --porcelain)" ]]; then
  echo "Working tree is not clean. Commit or stash changes before releasing." >&2
  exit 1
fi

if git rev-parse "${TAG}" >/dev/null 2>&1; then
  echo "Tag ${TAG} already exists locally."
  if [[ "$(git rev-parse "${TAG}^{commit}")" != "$(git rev-parse HEAD)" ]]; then
    echo "Existing tag ${TAG} does not point to HEAD — refusing to publish mismatched artifacts." >&2
    exit 1
  fi
  read -r -p "Proceed in publish-only mode (skip git tag/git push)? [y/N] " CONTINUE_PUBLISH_ONLY
  if [ "${CONTINUE_PUBLISH_ONLY}" != "y" ] && [ "${CONTINUE_PUBLISH_ONLY}" != "Y" ]; then
    echo "Aborting release."
    exit 1
  fi
  PUBLISH_ONLY=1
fi

# Preflight checks
echo "Running preflight checks..."

# 1) Run tests
echo "Running tests (swift test)"
if ! swift test; then
  echo "Tests failed — aborting release." >&2
  exit 1
fi

# 2) Record the exact source revision used by the package.
LOCAL=$(git rev-parse HEAD)
BRANCH=$(git rev-parse --abbrev-ref HEAD)
echo "Current branch: ${BRANCH} at ${LOCAL}"

# 3) Confirm with user
if [ "${PUBLISH_ONLY}" -eq 1 ]; then
  read -r -p "Proceed with build and remote publication for existing tag ${TAG}? [y/N] " CONFIRM
else
  read -r -p "Proceed to build and create tag ${TAG} locally on branch ${BRANCH}? [y/N] " CONFIRM
fi
if [ "${CONFIRM}" != "y" ] && [ "${CONFIRM}" != "Y" ]; then
  echo "Aborting release." 
  exit 1
fi

echo "Building artifacts"
FASTCALC_VERSION="${APP_VERSION}" \
FASTCALC_BUILD_NUMBER="$(git rev-list --count HEAD)" \
./buildapp.sh

ZIP="dist/$(ls dist | grep -E '\.zip$' | tail -n1)"
DMG="dist/$(ls dist | grep -E '\.dmg$' | tail -n1)"

# Calculate SHA-256 checksums and write a checksums file
echo "Calcolo checksum SHA-256 degli artefatti"
ZIP_SHA=$(shasum -a 256 "${ZIP}" | awk '{print $1}')
DMG_SHA=$(shasum -a 256 "${DMG}" | awk '{print $1}')
echo "${ZIP_SHA}  $(basename "${ZIP}")" > "${ROOT_DIR}/dist/SHA256SUMS"
echo "${DMG_SHA}  $(basename "${DMG}")" >> "${ROOT_DIR}/dist/SHA256SUMS"

# Prepare release notes including checksums
NOTES_FILE="$(mktemp)"
trap 'rm -f "${NOTES_FILE}"' EXIT
cat > "${NOTES_FILE}" <<EOF
Release ${TAG}

Artifacts:
- ${ZIP}  SHA256: ${ZIP_SHA}
- ${DMG}  SHA256: ${DMG_SHA}

See dist/SHA256SUMS for the same checksums.

Local signing is used for this build. Apple notarization is not included.
EOF

if [ "${PUBLISH_ONLY}" -eq 0 ]; then
  echo "Creating annotated tag ${TAG}"
  git tag -a "${TAG}" -m "Release ${TAG}"
  echo "Tag ${TAG} created locally after successful packaging. Push it manually before publication."
fi

if command -v gh >/dev/null 2>&1; then
  REMOTE_TAG_REFS="$(git ls-remote --tags origin "refs/tags/${TAG}" "refs/tags/${TAG}^{}")"
  if [[ -z "${REMOTE_TAG_REFS}" ]]; then
    echo "Remote tag ${TAG} is not available. Skipping GitHub publication; push it manually, then rerun in publish-only mode." >&2
    exit 0
  fi

  REMOTE_COMMIT="$(printf "%s\n" "${REMOTE_TAG_REFS}" | awk '$2 ~ /\^\{\}$/ { print $1; exit }')"
  if [[ -z "${REMOTE_COMMIT}" ]]; then
    REMOTE_COMMIT="$(printf "%s\n" "${REMOTE_TAG_REFS}" | awk 'NR == 1 { print $1; exit }')"
  fi
  if [[ "${REMOTE_COMMIT}" != "${LOCAL}" ]]; then
    echo "Remote tag ${TAG} points to ${REMOTE_COMMIT}, but local artifacts were built from ${LOCAL}. Aborting publication." >&2
    exit 1
  fi

  if gh release view "${TAG}" >/dev/null 2>&1; then
    echo "GitHub release ${TAG} already exists — uploading/replacing assets"
    gh release upload "${TAG}" "${ZIP}" "${DMG}" "${ROOT_DIR}/dist/SHA256SUMS" --clobber
    gh release edit "${TAG}" --notes-file "${NOTES_FILE}"
  else
    echo "Creating GitHub release ${TAG} and uploading assets (with checksums)"
    gh release create "${TAG}" "${ZIP}" "${DMG}" "${ROOT_DIR}/dist/SHA256SUMS" --title "${TAG}" --notes-file "${NOTES_FILE}"
  fi
else
  echo "gh CLI not found — remote publication skipped, artifacts available in dist/:"
  echo "  ${ZIP}"
  echo "  ${DMG}"
  echo "Checksums written to dist/SHA256SUMS:"
  cat "${ROOT_DIR}/dist/SHA256SUMS"
  echo "Install GitHub CLI and run: gh release create ${TAG} ${ZIP} ${DMG} dist/SHA256SUMS --title ${TAG} --notes-file <file-with-checksums>"
fi

echo "Release script finished."
