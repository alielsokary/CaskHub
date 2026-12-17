#!/bin/bash
# Uploads an archive's dSYMs to Sentry so crash reports symbolicate.
# Run manually after archiving a release (no release pipeline exists yet):
#   SENTRY_AUTH_TOKEN=... SENTRY_ORG=... SENTRY_PROJECT=... \
#     ./Scripts/upload_dsyms.sh ~/path/to/CaskHub.xcarchive
set -euo pipefail

archive="${1:?usage: upload_dsyms.sh <path-to-.xcarchive>}"
dsyms="$archive/dSYMs"

command -v sentry >/dev/null 2>&1 || {
    echo "error: sentry not found, brew install getsentry/tools/sentry" >&2
    exit 1
}
: "${SENTRY_AUTH_TOKEN:?SENTRY_AUTH_TOKEN is not set}"
: "${SENTRY_ORG:?SENTRY_ORG is not set}"
: "${SENTRY_PROJECT:?SENTRY_PROJECT is not set}"
[ -d "$dsyms" ] || {
    echo "error: no dSYMs directory inside $archive" >&2
    exit 1
}

# Org and project come from SENTRY_ORG and SENTRY_PROJECT; a stored `sentry auth login` would otherwise win over the token.
SENTRY_FORCE_ENV_TOKEN=1 sentry debug-files upload "$dsyms"
