# The rollout dashboard on Fly: Node's own HTTP server and SQLite, no npm packages.
FROM node:25-slim@sha256:81db02c4b671288a03915da9534dbd54f96d0e7c24d80ccc54f5b36b2e684370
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
