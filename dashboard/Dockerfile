# The rollout dashboard on Fly: Node's own HTTP server and SQLite, no npm packages.
FROM node:26-slim@sha256:a74d637856659a6f5bb7e8e815a0c9c0be1901711ae0d0279c1e8a53e8d0c27e
# Refresh Debian security fixes in the pinned image. The server uses Node built-ins, so
# the runtime needs neither npm nor its bundled dependencies.
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y \
    && rm -rf /var/lib/apt/lists/* /usr/local/lib/node_modules/npm /usr/local/bin/npm /usr/local/bin/npx

WORKDIR /app
COPY package.json server.mjs store.mjs metrics.mjs auth.mjs ./
COPY public ./public
COPY scripts ./scripts
ENV NODE_ENV=production PORT=8080 DB_PATH=/data/rollout.db NODE_OPTIONS=--disable-warning=ExperimentalWarning
COPY docker-entrypoint.sh /usr/local/bin/
EXPOSE 8080
# The entrypoint gives the data folder to the `node` user and runs the server as that user.
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["node", "server.mjs"]
