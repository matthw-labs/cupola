#!/bin/sh
# Makes the Docker host what it should be, whatever the last user left there.
#
# The managers keep their data in the lab's state, which a reset restores. The
# containers and the images are on a disk no snapshot copies, so they are put
# back from here: what the household runs is in ../stacks, one Compose file for
# each, and `/srv/household`, which homelab.py writes when it has made them,
# says how each should be found.
set -eu
REGISTRY=registry.home.test:5000
SMALL=$REGISTRY/home/app:1

# An image with nothing but a shell, made of this container's own: the
# household needs no download.
make_images() {
  docker image inspect "$SMALL" "$REGISTRY/home/app:2" >/dev/null 2>&1 && return
  work=$(mktemp -d)
  mkdir -p "$work/root/bin" "$work/root/lib" "$work/root/tmp"
  cp /bin/busybox "$work/root/bin/"
  cp /lib/ld-musl-*.so.1 "$work/root/lib/"
  for name in sh sleep date echo true; do
    ln -s busybox "$work/root/bin/$name"
  done
  cp /homelab/docker/app/app.sh "$work/root/app.sh"
  for version in 1 2; do
    tar -C "$work/root" -c . | docker import \
      --change 'ENTRYPOINT ["sh", "/app.sh"]' \
      --change "ENV VERSION=$version" \
      --change "LABEL org.opencontainers.image.version=$version.0.0" \
      - "$REGISTRY/home/app:$version" >/dev/null
  done
  rm -rf "$work"
}

# What the registry holds is in the state: it is filled once, and restored.
fill_registry() {
  docker compose -f /homelab/managers/compose.yaml up -d registry
  until wget -q -O /dev/null "http://$REGISTRY/v2/"; do sleep 1; done
  if [ -d /srv/registry/docker/registry/v2/repositories/home/recipes ]; then
    # Whoever was here last may have cleaned the host's images.
    docker image inspect "$SMALL" >/dev/null 2>&1 || docker pull -q "$SMALL"
    return
  fi
  make_images
  docker push -q "$SMALL"
  # `recipes` has moved on since it was installed: the host still runs the
  # first image, and the registry holds the second under the same name.
  docker tag "$SMALL" "$REGISTRY/home/recipes:latest"
  docker push -q "$REGISTRY/home/recipes:latest"
  docker tag "$REGISTRY/home/app:2" "$REGISTRY/home/recipes:latest"
  docker push -q "$REGISTRY/home/recipes:latest"
}

# The image `recipes` was installed from, by the name the registry has since
# given to another.
age_recipes() {
  first=$(docker image inspect -f '{{.Id}}' "$SMALL")
  held=$(docker image inspect -f '{{.Id}}' "$REGISTRY/home/recipes:latest" 2>/dev/null || true)
  [ "$first" != "$held" ] || return 0
  docker tag "$SMALL" "$REGISTRY/home/recipes:latest"
}

if [ ! -f /srv/household ]; then
  # A house being made: nothing of an earlier one is left but its images. Its
  # managers came up with the daemon, and have already written in this one.
  docker ps -aq | xargs -r docker rm -fv >/dev/null
  docker network prune -f >/dev/null
  rm -rf /srv/portainer /srv/dockhand /srv/arcane /srv/arcane-2 \
    /srv/komodo/db /srv/komodo/keys /etc/komodo/*
fi
# Docker would make them root's, and Arcane is not.
for folder in arcane/data arcane/projects arcane-2/data arcane-2/projects; do
  mkdir -p "/srv/$folder"
done
chown -R 1000:1000 /srv/arcane /srv/arcane-2

fill_registry
age_recipes
# Komodo reads its agent's key once, as it starts, so the agent makes it first.
docker compose -f /homelab/managers/compose.yaml up -d komodo-periphery
until [ -s /srv/komodo/keys/periphery.pub ]; do sleep 1; done
docker compose -f /homelab/managers/compose.yaml up -d

[ -f /srv/household ] || exit 0
while read -r stack should; do
  compose() { docker compose -p "$stack" -f "/homelab/stacks/$stack.yaml" "$@" </dev/null; }
  case "$should" in
    up) compose up -d --no-recreate --pull never ;;
    stopped) compose up -d --no-recreate --pull never && compose stop ;;
    down) compose down ;;
  esac
done </srv/household

# An update installed by whoever was here last is taken back.
running=$(docker ps -q --filter label=com.docker.compose.project=recipes)
if [ "$(docker inspect -f '{{.Image}}' $running)" != "$(docker image inspect -f '{{.Id}}' "$SMALL")" ]; then
  docker compose -p recipes -f /homelab/stacks/recipes.yaml up -d --force-recreate --pull never
fi
# One container that belongs to no project at all.
docker container inspect scanner >/dev/null 2>&1 ||
  docker run -d --name scanner --restart unless-stopped -e NAME=scanner "$SMALL"
docker start scanner
