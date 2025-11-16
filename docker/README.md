# Signal-LG Docker Build

Automates building signed `nightly-prod-release` and `play-prod-release` APKs inside a containerized Android toolchain (JDK 21, Android SDK 37, Build Tools 36.0.0, NDK 28.0.13004108, CMake 3.22.1).

## Quick Start (Wrapper Script)

1. Optional: copy `docker/.env.example` to `docker/.env` and set your keystore path and credentials:
   ```bash
   cp docker/.env.example docker/.env
   ```
2. Run the build (defaults to `nightly-prod-release` and `play-prod-release` using `~/.android/debug.keystore` if `docker/.env` is not set):
   ```bash
   ./docker/build.sh
   ```
   Or pass a custom keystore and specific variant(s) on the command line:
   ```bash
   ./docker/build.sh \
     --keystore /path/to/your-release.jks \
     --alias your-alias \
     --store-pass 'your-store-password' \
     --key-pass 'your-key-password' \
     nightly-prod-release play-prod-release
   ```

Signed APKs, `output-metadata.json`, and `mapping.txt` are written to `local/app_YYYYMMDD/` (matching the existing `local/` layout):
```
local/app_YYYYMMDD/
├── nightlyProd/release/
└── playProd/release/
```

## Using Docker Compose

```bash
cp docker/.env.example docker/.env
# Edit docker/.env with your HOST_UID, HOST_GID, KEYSTORE_PATH, KEYSTORE_PASSWORD, KEY_ALIAS, KEY_PASSWORD
docker compose -f docker/docker-compose.yaml run --rm signal-lg-builder
```

To build a single variant:
```bash
docker compose -f docker/docker-compose.yaml run --rm signal-lg-builder play-prod-release
```

## Using `docker build` / `docker run` Directly

```bash
docker build -t signal-lg-builder --build-arg UID=$(id -u) --build-arg GID=$(id -g) docker/

docker run --rm \
  --user "$(id -u):$(id -g)" \
  -v "$(pwd):/app" \
  -v "$(pwd)/local:/out" \
  -v "${HOME}/.android/debug.keystore:/keystore/keystore.jks:ro" \
  -v signal-lg-gradle-cache:/home/builder/.gradle \
  -e KEYSTORE_PASSWORD=android \
  -e KEY_ALIAS=androiddebugkey \
  -e KEY_PASSWORD=android \
  signal-lg-builder nightly-prod-release play-prod-release
```
