# Ringfour Virtual

The device-side development stack for a simulated Base101. Base101 owns the
robot model, ROS graph, and simulated profile. This project pins Base101 as a
Git submodule and builds the Ringfour Agent, SDK input, daemon, and Runner from
their source checkouts. It has no source, package, Docker build, or database
dependency on the Platform API. The daemon connects to the API using the
documented device protocol at `PLATFORM_API_URL`.

## One-time setup

From this repository:

```sh
git submodule update --init --recursive
cd dependencies/base101
pixi install
pixi run setup
```

Base101's first setup builds its ROS/MuJoCo workspace. Keep the simulator
running in its own terminal:

```sh
cd dependencies/base101
pixi run up
pixi run sim base
```

The simulator creates the `base101_default` Docker network. In another
terminal, start the Platform server from `../ringfour-platform` with `./up.sh`. Then
start the device side here:

```sh
./up.sh
docker compose -f compose.yaml logs -f agent daemon runner
```

`./up.sh` uses Buildx Bake to build Agent with the SDK source as its named
build context, and daemon and Runner from the Platform app directories. It
grants read access only to those four sibling source folders, as required by
recent Buildx versions. It generates a private local Runner token in the
ignored `.env` file. Before building the Runner image, it also builds the SDK,
Platform runtime, and optional `ringfour-ui` wheels into the Runner's local
wheelhouse. A mission must still pin `ringfour-ui` and its transitive Gradio
dependencies in its hash-checked lock to install the UI package. Configure
`PLATFORM_API_URL` in that file only if the server is not at
`http://host.docker.internal:8080`.

Create/enroll the simulated robot through the normal Platform CLI flow; this
stack does not bypass Auth0 or organization authorization. The Agent uses
Base101's `profiles/base101.yaml` and ROS domain 187. Runner connects to the
Agent over the Compose network at `ws://agent:10101`; the same TCP listener is
published on localhost:10101 for local tools. The Agent's trusted TCP mode
grants operator permissions to peers on this private simulator network so
Runner missions can use motion APIs. Do not copy that setting to an exposed or
untrusted robot network. The Agent uses ROS simulation time so freshness checks
compare odometry stamps against the simulator clock. No socket volume or
permission initializer is needed.
The daemon is reachable on localhost:8081 and its
read-only status page on localhost:8083. The simulator dashboard is at
localhost:8890.

### App capability inventory

The Daemon reads the real Agent hello at the instance-specific Agent network
alias and reports its profile, capabilities and named instances over the
enrolled machine connection. `up.sh` and `upn.sh` read the active deployment
engine's OS/architecture with `docker info` and pass them to the Daemon; its
container architecture is not used as a substitute. Optional
`RINGFOUR_ENGINE_NATIVE_FACTS` is a comma-separated list of operator-verified
host prerequisites. Starting Compose directly without engine platform values
leaves App reporting disabled. Existing legacy execution continues as before.

After the AP-02 Platform reset, existing device credentials refer to discarded
robot records. Re-enroll through the documented pairing workflow before
expecting inventory reports. See the Platform `docs/human-testing/AP-03.md`.
If the Platform Adminer viewer is running on localhost:8083, use
`RINGFOUR_STATUS_HOST_PORT=8085 ./up.sh -d` to avoid the status-page port conflict.

Stop the Ringfour device side with `./down.sh`. Stop Base101 separately with
`cd dependencies/base101 && pixi run sim-stop && pixi run down`. Volumes are
kept by default; `./down.sh -v` deletes the device-side state.

## Multiple virtual robots

Start several isolated device-side instances with:

```sh
./upn.sh 3
```

`upn.sh` builds the images once, then gives each robot its own Base101/MuJoCo
simulator, ROS domain, Docker network, Ringfour Compose project, and persistent
device-side state. The first instance uses the normal localhost ports. Each
additional instance adds 10 to every published port; for example, instance 2
uses agent port 10111, daemon/status/local-development ports 8091, 8093, and
8094. The simulators are headless and independent: commands sent to one
virtual robot do not move the others.

Manage an individual instance with its project name, for example:

```sh
BASE101_NETWORK_NAME=ringfour-sim-2_default \
  docker compose -p ringfour-virtual-2 -f compose.yaml logs -f
BASE101_NETWORK_NAME=ringfour-sim-2_default \
  docker compose -p ringfour-virtual-2 -f compose.yaml down
docker compose -p ringfour-sim-2 -f compose.sim.yaml down
```

Stop the Ringfour project before its matching simulator project so Docker can
remove the simulator network cleanly.

## Boundary

The API/server stack remains under `ringfour-platform/infra/server`. It does not build
or run Agent, Runner, daemon, or Base101. The device-side services in this
project use only published HTTP/WebSocket protocols across that boundary.
There is no shared source tree, package reference, or Docker network between
the API and device-side Compose projects.

The local simulator validates development workflows; it does not satisfy
hardware/ROS acceptance gates that explicitly require a physical device.
