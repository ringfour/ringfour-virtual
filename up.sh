#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$root"
for source in "$root/../ringfour-agent" "$root/../ringfour-sdk" \
              "$root/../ringfour-platform/apps/daemon" "$root/../ringfour-platform/apps/runner"; do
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
if ! docker network inspect base101_default >/dev/null 2>&1; then
  cat >&2 <<'EOF'
Base101's simulator network is missing. Start its ROS environment first:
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

docker buildx bake -f compose.yaml \
  --allow "fs.read=$root/../ringfour-agent" \
  --allow "fs.read=$root/../ringfour-sdk" \
  --allow "fs.read=$root/../ringfour-platform/apps/daemon" \
  --allow "fs.read=$root/../ringfour-platform/apps/runner" \
  --load

exec docker compose --project-directory "$root" -f "$root/compose.yaml" up -d "$@"
