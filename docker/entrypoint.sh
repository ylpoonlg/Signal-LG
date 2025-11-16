#!/bin/bash
set -euo pipefail

# Default variants if none are passed via CLI arguments or BUILD_VARIANTS env var
if [ "$#" -gt 0 ]; then
  VARIANTS=("$@")
elif [ -n "${BUILD_VARIANTS:-}" ]; then
  read -r -a VARIANTS <<< "${BUILD_VARIANTS}"
else
  VARIANTS=("nightly-prod-release" "play-prod-release")
fi

OUTPUT_BASE="/out"
OUTPUT_NAME="${OUTPUT_NAME:-app_$(date +%Y%m%d)}"
OUT_DIR="${OUTPUT_BASE}/${OUTPUT_NAME}"

# Signing configuration
KEYSTORE_FILE="${KEYSTORE_FILE:-/keystore/keystore.jks}"
if [ ! -f "${KEYSTORE_FILE}" ]; then
  echo "Error: Keystore file not found at '${KEYSTORE_FILE}'." >&2
  echo "Mount your keystore to /keystore/keystore.jks or set KEYSTORE_FILE." >&2
  exit 1
fi

KEYSTORE_PASSWORD="${KEYSTORE_PASSWORD:-}"
KEY_ALIAS="${KEY_ALIAS:-}"
KEY_PASSWORD="${KEY_PASSWORD:-${KEYSTORE_PASSWORD}}"

if [ -z "${KEYSTORE_PASSWORD}" ] || [ -z "${KEY_ALIAS}" ]; then
  echo "Error: KEYSTORE_PASSWORD and KEY_ALIAS must be set for release signing." >&2
  exit 1
fi

# Track temporary state so we always restore the workspace cleanly
LOCAL_PROPS_BACKUP=""
TEMP_NIGHTLY_TAG=""

cleanup() {
  if [ -n "${LOCAL_PROPS_BACKUP}" ] && [ -f "${LOCAL_PROPS_BACKUP}" ]; then
    mv "${LOCAL_PROPS_BACKUP}" /app/local.properties
  elif [ -n "${LOCAL_PROPS_BACKUP}" ] && [ ! -f "${LOCAL_PROPS_BACKUP}" ]; then
    rm -f /app/local.properties
  fi

  if [ -n "${TEMP_NIGHTLY_TAG}" ]; then
    git -C /app tag -d "${TEMP_NIGHTLY_TAG}" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

# Temporarily point local.properties sdk.dir to the container's ANDROID_HOME
if [ -f /app/local.properties ]; then
  LOCAL_PROPS_BACKUP="/tmp/local.properties.bak.$$"
  cp /app/local.properties "${LOCAL_PROPS_BACKUP}"
else
  LOCAL_PROPS_BACKUP="/tmp/local.properties.none.$$"
fi
echo "sdk.dir=${ANDROID_HOME}" > /app/local.properties

ensure_nightly_tag() {
  local existing_tag
  existing_tag=$(git -C /app tag --points-at HEAD | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+-nightly-[0-9]+-[0-9]$' | head -n 1 || true)
  if [ -n "${existing_tag}" ]; then
    echo "Using existing nightly tag on HEAD: ${existing_tag}"
    return 0
  fi

  if [ -n "${NIGHTLY_TAG:-}" ]; then
    TEMP_NIGHTLY_TAG="${NIGHTLY_TAG}"
  else
    local canonical_code canonical_name base_version
    canonical_code=$(grep -E '^val canonicalVersionCode\s*=' /app/app/build.gradle.kts | sed -E 's/[^0-9]*([0-9]+).*/\1/')
    canonical_name=$(grep -E '^val canonicalVersionName\s*=' /app/app/build.gradle.kts | sed -E 's/.*"([^"]+)".*/\1/')
    base_version=$(echo "${canonical_name}" | sed -E 's/^([0-9]+\.[0-9]+\.[0-9]+).*/\1/')
    if [ -z "${canonical_code}" ] || [ -z "${base_version}" ]; then
      echo "Error: Could not determine canonicalVersionCode/canonicalVersionName from app/build.gradle.kts." >&2
      exit 1
    fi
    TEMP_NIGHTLY_TAG="v${base_version}-nightly-${canonical_code}-0"
  fi

  echo "No nightly tag on HEAD; creating temporary tag: ${TEMP_NIGHTLY_TAG}"
  git -C /app tag "${TEMP_NIGHTLY_TAG}" HEAD
}

SIGNING_ARGS=(
  "-Pandroid.injected.signing.store.file=${KEYSTORE_FILE}"
  "-Pandroid.injected.signing.store.password=${KEYSTORE_PASSWORD}"
  "-Pandroid.injected.signing.key.alias=${KEY_ALIAS}"
  "-Pandroid.injected.signing.key.password=${KEY_PASSWORD}"
)

build_variant() {
  local variant="$1"
  local gradle_task apk_src mapping_src dest_sub

  case "${variant}" in
    nightly-prod-release|nightlyProdRelease)
      ensure_nightly_tag
      gradle_task=":Signal-Android:assembleNightlyProdRelease"
      apk_src="/app/app/build/outputs/apk/nightlyProd/release"
      mapping_src="/app/app/build/outputs/mapping/nightlyProdRelease/mapping.txt"
      dest_sub="nightlyProd/release"
      ;;
    play-prod-release|playProdRelease)
      gradle_task=":Signal-Android:assemblePlayProdRelease"
      apk_src="/app/app/build/outputs/apk/playProd/release"
      mapping_src="/app/app/build/outputs/mapping/playProdRelease/mapping.txt"
      dest_sub="playProd/release"
      ;;
    *)
      echo "Error: Unknown build variant '${variant}'." >&2
      echo "Supported variants: nightly-prod-release, play-prod-release" >&2
      exit 1
      ;;
  esac

  echo "=========================================="
  echo "Building ${variant} (${gradle_task})"
  echo "=========================================="

  ./gradlew --no-daemon --console=plain "${gradle_task}" "${SIGNING_ARGS[@]}"

  local dest_dir="${OUT_DIR}/${dest_sub}"
  mkdir -p "${dest_dir}"

  cp "${apk_src}"/*.apk "${dest_dir}/"
  if [ -f "${apk_src}/output-metadata.json" ]; then
    cp "${apk_src}/output-metadata.json" "${dest_dir}/"
  fi
  if [ -f "${mapping_src}" ]; then
    cp "${mapping_src}" "${dest_dir}/"
  fi

  echo "Verifying APK signatures in ${dest_dir}..."
  for apk in "${dest_dir}"/*.apk; do
    apksigner verify "${apk}"
  done

  echo "Outputs written to ${dest_dir}:"
  ls -lh "${dest_dir}"
}

for variant in "${VARIANTS[@]}"; do
  build_variant "${variant}"
done

echo "All builds completed successfully! Outputs in: ${OUT_DIR}"
