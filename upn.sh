#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'EOF'
Usage: ./upn.sh COUNT [docker compose up options]

Start COUNT independent virtual robots in the background. Each robot gets its
own Base101/MuJoCo simulator, ROS domain, Docker network, Ringfour Compose
project, persistent volumes, and host ports. Extra options are passed to the
Ringfour `docker compose up` command for every instance.
EOF
}

if [[ ${1:-} == "-h" || ${1:-} == "--help" ]]; then
  usage
  exit 0
fi

if [[ $# -eq 0 || ! $1 =~ ^[1-9][0-9]*$ || $1 -gt 40 ]]; then
  usage >&2
  echo "COUNT must be an integer from 1 through 40." >&2
  exit 2
fi

count="$1"
shift

# Export once for all numbered Compose projects, including those that reuse
# images instead of invoking up.sh.
engine_platform="$(docker info --format '{{.OSType}} {{.Architecture}}')"
read -r engine_os engine_architecture <<< "$engine_platform"
export RINGFOUR_ENGINE_OS="${RINGFOUR_ENGINE_OS:-$engine_os}"
export RINGFOUR_ENGINE_ARCHITECTURE="${RINGFOUR_ENGINE_ARCHITECTURE:-$engine_architecture}"

echo "Building the shared simulator images"
docker build \
  --target runtime \
  --tag multiros:jazzy-rendering \
  --file "$root/dependencies/base101/tools/multiros/docker/Dockerfile" \
  "$root/dependencies/base101/tools/multiros"
RINGFOUR_ROS_DOMAIN_ID=187 \
  docker compose --project-directory "$root" -f "$root/compose.sim.yaml" \
  build simulator

for ((instance = 1; instance <= count; instance++)); do
  offset=$(((instance - 1) * 10))
  project="ringfour-virtual-$instance"
  simulator_project="ringfour-sim-$instance"
  simulator_network="${simulator_project}_default"
  agent_alias="$project-agent"
  runner_alias="$project-runner"
  daemon_alias="$project-daemon"
  ros_domain=$((186 + instance))
  agent_port=$((10101 + offset))
  daemon_port=$((8081 + offset))
  status_port=$((8083 + offset))
  local_dev_port=$((8084 + offset))

  echo "Starting $simulator_project (ROS domain $ros_domain)"
  COMPOSE_PROJECT_NAME="$simulator_project" \
  RINGFOUR_ROS_DOMAIN_ID="$ros_domain" \
    docker compose --project-directory "$root" -f "$root/compose.sim.yaml" \
    up -d --no-build

  echo "Starting $project (agent :$agent_port, daemon :$daemon_port, status :$status_port, local dev :$local_dev_port)"

  instance_environment=(
    "COMPOSE_PROJECT_NAME=$project"
    "BASE101_NETWORK_NAME=$simulator_network"
    "RINGFOUR_ROS_DOMAIN_ID=$ros_domain"
    "RINGFOUR_AGENT_NETWORK_ALIAS=$agent_alias"
    "RINGFOUR_RUNNER_NETWORK_ALIAS=$runner_alias"
    "RINGFOUR_DAEMON_NETWORK_ALIAS=$daemon_alias"
    "RINGFOUR_AGENT_HOST_PORT=$agent_port"
    "RINGFOUR_DAEMON_HOST_PORT=$daemon_port"
    "RINGFOUR_STATUS_HOST_PORT=$status_port"
    "RINGFOUR_LOCAL_DEV_HOST_PORT=$local_dev_port"
  )

  if [[ $instance -eq 1 ]]; then
    env "${instance_environment[@]}" "$root/up.sh" -d "$@"
  else
    env "${instance_environment[@]}" \
      docker compose --project-directory "$root" -f "$root/compose.yaml" \
      up -d "$@"
  fi
done

echo "Started $count independent virtual robot(s)."
