#!/bin/sh
# Starts the dashboard as the unprivileged `node` user. Fly mounts the volume owned by root,
# and images before this one wrote the database as root, so the data folder is handed to `node`
# first; this is the only step that runs as root.
set -eu
data_dir=$(dirname "${DB_PATH:-/data/rollout.db}")
mkdir -p "$data_dir"
chown -R node:node "$data_dir"
exec setpriv --reuid=node --regid=node --init-groups -- "$@"
