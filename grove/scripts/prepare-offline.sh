#!/usr/bin/env bash
set -Eeuo pipefail

IMAGE="${IMAGE:-datashield/rock-grove:0.0.0.9000}"
OUT_DIR="${1:-offline-bundle}"
PLATFORM="${PLATFORM:-linux/amd64}"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
GROVE_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"
IMAGE_FILE="${IMAGE//[:\/]/_}.tar"

command -v docker >/dev/null || { echo "docker is required" >&2; exit 1; }
docker image inspect "${IMAGE}" >/dev/null 2>&1 || {
  echo "Image ${IMAGE} is not present. Run 'make build-image' first." >&2; exit 1;
}

mkdir -p "${OUT_DIR}"
OUT_DIR="$(cd "${OUT_DIR}" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

echo "Validating DataSHIELD packages in ${IMAGE}..."
docker run --rm --entrypoint Rscript "${IMAGE}" -e '
  stopifnot(
    requireNamespace("dsBase", quietly=TRUE),
    requireNamespace("dsTidyverse", quietly=TRUE),
    requireNamespace("dsGeospatial", quietly=TRUE)
  )
'

echo "Collecting recursive R runtime dependency inventory..."
docker run --rm \
  -v "${SCRIPT_DIR}:/offline-scripts:ro" \
  -v "${TMP}:/offline-output" \
  --entrypoint Rscript "${IMAGE}" \
  /offline-scripts/offline-package-manifest.R /offline-output/r-packages.csv

echo "Collecting Debian package inventory..."
docker run --rm --entrypoint dpkg-query "${IMAGE}" \
  -W -f='${binary:Package}\t${Version}\n' \
  > "${TMP}/debian-packages.tsv"

docker image inspect "${IMAGE}" > "${TMP}/image-inspect.json"
printf '%s\n' "${IMAGE}" > "${TMP}/image-reference.txt"
printf '%s\n' "${PLATFORM}" > "${TMP}/platform.txt"
if git -C "${GROVE_DIR}/.." rev-parse --show-toplevel >/dev/null 2>&1; then
  git -C "${GROVE_DIR}/.." rev-parse HEAD > "${TMP}/source-commit.txt"
else
  printf '%s\n' "unknown (source directory is not a Git checkout)" > "${TMP}/source-commit.txt"
fi

cat > "${TMP}/README.txt" <<'EOF'
GROVE offline deployment bundle

Contents:
- docker-image.tar: complete Docker image, including installed R packages and OS libraries
- r-packages.csv: recursive Depends/Imports/LinkingTo dependency inventory for dsBase,
  dsTidyverse and dsGeospatial, with installed versions and library paths
- debian-packages.tsv: installed Debian package inventory
- image-inspect.json, image-reference.txt and platform.txt: image metadata
- source-commit.txt: source repository revision used when preparing the bundle

Transfer this directory's archive and SHA256SUMS together. On the offline host,
verify the checksum, load the image with docker load, configure grove/.env and
start the profile with Docker Compose. No package repositories are contacted
during deployment.
EOF

echo "Exporting image (this can take several minutes)..."
docker save --output "${TMP}/docker-image.tar" "${IMAGE}"

BUNDLE_NAME="rock-grove-offline-bundle.tar.gz"
tar -C "${TMP}" -czf "${OUT_DIR}/${BUNDLE_NAME}" .
(
  cd "${OUT_DIR}"
  sha256sum "${BUNDLE_NAME}" > SHA256SUMS
)
echo "Created:"
echo "  ${OUT_DIR}/${BUNDLE_NAME}"
echo "  ${OUT_DIR}/SHA256SUMS"
