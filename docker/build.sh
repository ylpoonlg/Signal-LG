#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

if [ -f "${SCRIPT_DIR}/.env" ]; then
  set -a
  # Filter out readonly bash variables (like UID) if present in .env
  # shellcheck disable=SC1090
  source <(grep -vE '^(UID|GID)=' "${SCRIPT_DIR}/.env")
  set +a
fi

KEYSTORE_PATH="${KEYSTORE_PATH:-${HOME}/.android/debug.keystore}"
KEYSTORE_PASSWORD="${KEYSTORE_PASSWORD:-android}"
KEY_ALIAS="${KEY_ALIAS:-androiddebugkey}"
KEY_PASSWORD="${KEY_PASSWORD:-${KEYSTORE_PASSWORD}}"
OUTPUT_NAME="${OUTPUT_NAME:-}"
NO_BUILD=false
VARIANTS=()

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS] [VARIANTS...]

Build signed Signal-LG APKs inside Docker.

Variants (default: nightly-prod-release play-prod-release):
  nightly-prod-release
  play-prod-release

Options:
  -k, --keystore PATH       Path to keystore file (default: \$KEYSTORE_PATH or ~/.android/debug.keystore)
  -a, --alias ALIAS         Key alias (default: \$KEY_ALIAS or androiddebugkey)
  -p, --store-pass PASS     Keystore password (default: \$KEYSTORE_PASSWORD or android)
      --key-pass PASS       Key password (default: \$KEY_PASSWORD or store password)
  -o, --output-name NAME    Output folder under local/ (default: app_YYYYMMDD)
      --no-build            Skip building/updating the Docker image before running
  -h, --help                Show this help message
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    -k|--keystore)
      KEYSTORE_PATH="$2"
      shift 2
      ;;
    -a|--alias)
      KEY_ALIAS="$2"
      shift 2
      ;;
    -p|--store-pass)
      KEYSTORE_PASSWORD="$2"
      shift 2
      ;;
    --key-pass)
      KEY_PASSWORD="$2"
      shift 2
      ;;
    -o|--output-name)
      OUTPUT_NAME="$2"
      shift 2
      ;;
    --no-build)
      NO_BUILD=true
      shift
      ;;
    --rebuild)
      NO_BUILD=false
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      VARIANTS+=("$1")
      shift
      ;;
  esac
done

KEYSTORE_PATH="${KEYSTORE_PATH/#\~/${HOME}}"
if [ ! -f "${KEYSTORE_PATH}" ]; then
  echo "Error: Keystore not found at '${KEYSTORE_PATH}'." >&2
  exit 1
fi

UID_VAL="$(id -u)"
GID_VAL="$(id -g)"

if [ "${NO_BUILD}" = false ]; then
  echo "Ensuring Docker image signal-lg-builder is up to date..."
  docker build \
    --build-arg "UID=${UID_VAL}" \
    --build-arg "GID=${GID_VAL}" \
    -t signal-lg-builder \
    "${SCRIPT_DIR}"
fi

DOCKER_ARGS=(
  --rm
  --user "${UID_VAL}:${GID_VAL}"
  -v "${REPO_ROOT}:/app"
  -v "${REPO_ROOT}/local:/out"
  -v "${KEYSTORE_PATH}:/keystore/keystore.jks:ro"
  -v "signal-lg-gradle-cache:/home/builder/.gradle"
  -e "KEYSTORE_FILE=/keystore/keystore.jks"
  -e "KEYSTORE_PASSWORD=${KEYSTORE_PASSWORD}"
  -e "KEY_ALIAS=${KEY_ALIAS}"
  -e "KEY_PASSWORD=${KEY_PASSWORD}"
)

if [ -n "${OUTPUT_NAME}" ]; then
  DOCKER_ARGS+=(-e "OUTPUT_NAME=${OUTPUT_NAME}")
fi
if [ -n "${NIGHTLY_TAG:-}" ]; then
  DOCKER_ARGS+=(-e "NIGHTLY_TAG=${NIGHTLY_TAG}")
fi
if [ -n "${NIGHTLY_URL:-}" ]; then
  DOCKER_ARGS+=(-e "NIGHTLY_URL=${NIGHTLY_URL}")
fi

docker run "${DOCKER_ARGS[@]}" signal-lg-builder ${VARIANTS[@]+"${VARIANTS[@]}"}
