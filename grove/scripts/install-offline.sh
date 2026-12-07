#!/usr/bin/env bash
set -Eeuo pipefail

ARCHIVE="${1:-}"
if [[ -z "${ARCHIVE}" ]]; then
  echo "Usage: $0 /path/to/rock-grove-offline-bundle.tar.gz" >&2
  exit 2
fi
[[ -f "${ARCHIVE}" ]] || { echo "Bundle not found: ${ARCHIVE}" >&2; exit 1; }
command -v docker >/dev/null || { echo "docker is required" >&2; exit 1; }
docker compose version >/dev/null 2>&1 || { echo "Docker Compose v2 is required" >&2; exit 1; }

ARCHIVE="$(cd "$(dirname "${ARCHIVE}")" && pwd)/$(basename "${ARCHIVE}")"
BUNDLE_DIR="$(dirname "${ARCHIVE}")"
(
  cd "${BUNDLE_DIR}"
  [[ -f SHA256SUMS ]] || { echo "SHA256SUMS must be alongside the bundle" >&2; exit 1; }
  sha256sum --check SHA256SUMS
)

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
GROVE_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
[[ -f "${GROVE_DIR}/.env" ]] || {
  echo "Missing ${GROVE_DIR}/.env. Copy .env.example to .env and configure credentials first." >&2
  exit 1
}

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT
tar -xzf "${ARCHIVE}" -C "${TMP}"
[[ -f "${TMP}/docker-image.tar" ]] || { echo "Bundle does not contain docker-image.tar" >&2; exit 1; }

echo "Loading the prebuilt GROVE image..."
docker load --input "${TMP}/docker-image.tar"

IMAGE="$(cat "${TMP}/image-reference.txt")"
echo "Checking required R packages in ${IMAGE}..."
docker run --rm --entrypoint Rscript "${IMAGE}" -e '
  stopifnot(
    requireNamespace("dsBase", quietly=TRUE),
    requireNamespace("dsTidyverse", quietly=TRUE),
    requireNamespace("dsGeospatial", quietly=TRUE)
  )
'

echo "Starting GROVE without pulling or building images..."
cd "${GROVE_DIR}"
docker compose -f docker-compose.yml up -d --remove-orphans --pull never
echo "GROVE is running. Check with: docker compose -f docker-compose.yml ps"
