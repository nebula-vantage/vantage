# The rollout dashboard on Fly: Node's own HTTP server and SQLite, no npm packages.
FROM node:24-slim
WORKDIR /app
COPY package.json server.mjs store.mjs metrics.mjs auth.mjs ./
COPY public ./public
COPY scripts ./scripts
ENV NODE_ENV=production PORT=8080 DB_PATH=/data/rollout.db NODE_OPTIONS=--disable-warning=ExperimentalWarning
EXPOSE 8080
CMD ["node", "server.mjs"]
