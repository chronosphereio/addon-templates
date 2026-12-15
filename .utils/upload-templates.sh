#!/usr/bin/env bash

set -euo pipefail

if [ -z "${BRANCH:-}" ]; then
  echo "BRANCH is not set"
  exit 1
fi

if [ -z "${S3_BUCKET:-}" ]; then
  echo "S3_BUCKET is not set"
  exit 1
fi

MANIFEST_TMP=$(mktemp)

if [[ -n "${DEBUG:-}" ]]; then
  echo "Manifest will be written to ${MANIFEST_TMP}"
else
  trap 'rm -f ${MANIFEST_TMP}' EXIT
fi

PATH_PREFIX="addon-templates/${BRANCH}"

# Caching is disabled on uploads since it may lead to inconsistent versions, is
# tougher to reason about, and we generally just don't need it for this scale.
function sync_templates() {
  aws s3 sync \
    templates/ \
    "s3://${S3_BUCKET}/${PATH_PREFIX}" \
    --cache-control "no-store, no-cache, must-revalidate, max-age=0" \
    --delete \
    --exact-timestamps \
    "$@"
}

# Upload YAML files as plain text so they render more easily in browser.
sync_templates --exclude "*" --include "*.yaml" --include "*.yml" --content-type "text/plain"
sync_templates --exclude "*.yaml" --exclude "*.yml" --include "*"

# =================================================================
# START: Upload the acronym map from its correct location
# =================================================================
echo "Uploading acronym map..."
aws s3 cp \
  .utils/front-end-support/acronym_map.json \
  "s3://${S3_BUCKET}/${PATH_PREFIX}/acronym_map.json" \
  --content-type "application/json" \
  --cache-control "no-store, no-cache, must-revalidate, max-age=0"
# =================================================================
# END: Added block
# =================================================================


echo "Generating and uploading manifest..."
# The manifest script needs PyYAML, which the CI host's python3 may not have.
# PyYAML 6.0.3 is the last release that still supports Python 3.9.
VENV_DIR=$(mktemp -d)
python3 -m venv "$VENV_DIR"
"$VENV_DIR/bin/pip" install --quiet --disable-pip-version-check "PyYAML==6.0.3"
"$VENV_DIR/bin/python" .utils/generate-manifest-json.py > "$MANIFEST_TMP"
rm -rf "$VENV_DIR"

aws s3 cp \
  "$MANIFEST_TMP" \
  "s3://${S3_BUCKET}/${PATH_PREFIX}/manifest.json" \
  --content-type "application/json" \
  --cache-control "no-store, no-cache, must-revalidate, max-age=0"

echo "Sync complete."