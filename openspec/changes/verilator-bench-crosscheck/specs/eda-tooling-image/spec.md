# Spec Delta

## MODIFIED Requirements

### Requirement: Local developer entry points use the new image

The repository's container entry points (`use-docker.sh`, `docker-compose.yml`, `docker/Makefile`) SHALL reference `ghcr.io/wortexx/newt-eda` so a developer gets the new image by default, including pulling `:dev` without building locally. The interactive container SHALL mount the repository at the same absolute path it has on the host, and start in that directory, so that path-dependent tool state created on the host (Bender's dependency checkouts) remains valid inside the container.

#### Scenario: Developer shell in the new image

- **WHEN** a developer runs `./use-docker.sh` on a clean checkout
- **THEN** they get an interactive shell inside `ghcr.io/wortexx/newt-eda:dev` (pulled from GHCR if not present), in the repository's host path, with the repository mounted there

#### Scenario: Host dependency checkouts are reused in the container

- **WHEN** a developer has run `bender checkout` on the host and then runs a Make target that invokes Bender inside the `use-docker.sh` container
- **THEN** Bender uses the existing checkouts, without removing or re-cloning any of them
