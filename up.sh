#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$root"
for source in "$root/../ringfour-agent" "$root/../ringfour-sdk" \
              "$root/../ringfour-platform/apps/daemon" "$root/../ringfour-platform/apps/runner" \
              "$root/../ringfour-platform/packages/python-runtime" \
              "$root/../ringfour-platform/packages/ringfour-ui"; do
  if [[ ! -d "$source" ]]; then
    echo "Required sibling source checkout is missing: $source" >&2
    exit 1
  fi
done

submodule_status="$(git -C "$root" submodule status dependencies/base101)"
if [[ "$submodule_status" != " "* ]]; then
  echo "Base101 is not checked out. Run: git submodule update --init --recursive" >&2
  exit 1
fi
simulator_network="${BASE101_NETWORK_NAME:-base101_default}"
if ! docker network inspect "$simulator_network" >/dev/null 2>&1; then
  cat >&2 <<EOF
Base101's simulator network ($simulator_network) is missing. Start its ROS environment first:
  cd dependencies/base101
  pixi install
  pixi run setup
  pixi run up
Then, in a separate terminal, run: pixi run sim base
EOF
  exit 1
fi

if [[ ! -s "$root/.env" ]]; then
  token="$(openssl rand -hex 32)"
  (umask 077; printf 'RUNNER_AUTH_TOKEN=%s\n' "$token" > "$root/.env")
fi

# The image may run under emulation; report the deployment engine's platform.
engine_platform="$(docker info --format '{{.OSType}} {{.Architecture}}')"
read -r engine_os engine_architecture <<< "$engine_platform"
export RINGFOUR_ENGINE_OS="${RINGFOUR_ENGINE_OS:-$engine_os}"
export RINGFOUR_ENGINE_ARCHITECTURE="${RINGFOUR_ENGINE_ARCHITECTURE:-$engine_architecture}"

wheel_dir="$(mktemp -d /tmp/ringfour-wheels.XXXXXX)"
trap 'rm -rf -- "$wheel_dir"' EXIT
sdk_epoch="$(git -C "$root/../ringfour-sdk" show -s --format=%ct HEAD)"
SOURCE_DATE_EPOCH="$sdk_epoch" uv build --wheel \
  --out-dir "$wheel_dir" "$root/../ringfour-sdk"
runtime_epoch="$(git -C "$root/../ringfour-platform" log -1 --format=%ct -- packages/python-runtime)"
SOURCE_DATE_EPOCH="$runtime_epoch" uv build --wheel --out-dir "$wheel_dir" \
  "$root/../ringfour-platform/packages/python-runtime"
ui_epoch="$(git -C "$root/../ringfour-platform" log -1 --format=%ct -- packages/ringfour-ui)"
if [[ -z "$ui_epoch" ]]; then
  ui_epoch="$(git -C "$root/../ringfour-platform" show -s --format=%ct HEAD)"
fi
SOURCE_DATE_EPOCH="$ui_epoch" uv build --wheel --out-dir "$wheel_dir" \
  "$root/../ringfour-platform/packages/ringfour-ui"

vendor_dir="$root/../ringfour-platform/apps/runner/vendor"
install -m 0644 \
  "$wheel_dir/ringfour_sdk-0.1.0.dev0-py3-none-any.whl" \
  "$wheel_dir/ringfour_platform_runtime-0.1.0.dev0-py3-none-any.whl" \
  "$wheel_dir/ringfour_ui-0.1.0.dev0-py3-none-any.whl" \
  "$vendor_dir/"
sha256sum \
  "$vendor_dir/ringfour_sdk-0.1.0.dev0-py3-none-any.whl" \
  "$vendor_dir/ringfour_platform_runtime-0.1.0.dev0-py3-none-any.whl" \
  "$vendor_dir/ringfour_ui-0.1.0.dev0-py3-none-any.whl"
rm -rf -- "$wheel_dir"
trap - EXIT

docker buildx bake -f compose.yaml \
  --allow "fs.read=$root/../ringfour-agent" \
  --allow "fs.read=$root/../ringfour-sdk" \
  --allow "fs.read=$root/../ringfour-platform/apps/daemon" \
  --allow "fs.read=$root/../ringfour-platform/apps/runner" \
  --load

exec docker compose --project-directory "$root" -f "$root/compose.yaml" up "$@"
