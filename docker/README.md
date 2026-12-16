# Docker Tools

## Building

Currently each part of the tool-flow has its own builder (compiles to binary) and runner (copies binary from builder).
Additionally, the main image used is the `all` image, it copies the binaries from all runners together into one.

`make build` will build all tool-specific runners and then the `all` runner.


Two tools have no builder stage and are installed directly in the `all` runner
from pinned upstream releases: Verible (static release tarball) and KLayout
(klayout.de's Ubuntu 24.04 `.deb`, SHA-256-checked, at the version
IHP-Open-PDK pins). `smoke-test.sh` checks every tool's version inside the
built image.

## Using the image

`./use-docker.sh` (repository root) pulls `ghcr.io/wortexx/newt-eda:dev` and
opens a shell in it. The repository is mounted **at its own host path**, not
at a fixed `/app`, and the shell starts there: `docker-compose.yml` takes the
path from `REPO_DIR`, which `use-docker.sh` sets. This keeps Bender checkouts
made on the host valid inside the container. Bender names checkout
directories after the absolute repository path, so under a different path it
re-clones them, which fails on macOS bind mounts (see
`target/verilator/README.md`, "Known environment gotcha"). Running
`docker-compose` directly without `REPO_DIR` stops with an error naming it.
