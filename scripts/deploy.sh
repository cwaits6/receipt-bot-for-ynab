#!/usr/bin/env bash
# Update the checkout, verify the pinned receiptbot image's cosign signature, then pull
# and restart it. An image that does not verify is never started.
#
#   scripts/deploy.sh            # git pull --ff-only first
#   scripts/deploy.sh --no-pull  # deploy what is checked out
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "${1:-}" != "--no-pull" ]; then
  git pull --ff-only
fi

compose=(docker compose -f docker-compose.yml)
case "$(uname -m)" in
  aarch64 | arm64) compose+=(-f docker-compose.arm64.yml) ;;
esac

image="$("${compose[@]}" config --format json \
  | python3 -c 'import json, sys; print(json.load(sys.stdin)["services"]["receiptbot"]["image"])')"
if [[ "$image" != *@sha256:* ]]; then
  echo "receiptbot image is not pinned by digest: $image" >&2
  exit 1
fi

# Signed by the shared container-build workflow (on main) for this repository, in a build
# triggered by a pushed tag. Pull request builds are signed too, but by a pull_request trigger.
echo "Verifying $image"
cosign verify "$image" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/krypsis-io/\.github/\.github/workflows/container-build\.yml@refs/heads/main$' \
  --certificate-github-workflow-repository cwaits6/receipt-bot-for-ynab \
  --certificate-github-workflow-trigger push \
  >/dev/null

"${compose[@]}" pull receiptbot
"${compose[@]}" up -d receiptbot

running="$(docker inspect --format '{{.Image}}' "$("${compose[@]}" ps -q receiptbot)")"
echo "receiptbot is running $image (local image id ${running#sha256:})"
