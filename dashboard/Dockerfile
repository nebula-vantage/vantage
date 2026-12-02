# The rollout dashboard on Fly: Node's own HTTP server and SQLite, no npm packages.
FROM node:24-slim@sha256:f3690d9da7fcdea20facb2f14f08cbd0f6e442164d8b4bae44f11e850597b48f
WORKDIR /app
COPY package.json server.mjs store.mjs metrics.mjs auth.mjs ./
COPY public ./public
COPY scripts ./scripts
ENV NODE_ENV=production PORT=8080 DB_PATH=/data/rollout.db NODE_OPTIONS=--disable-warning=ExperimentalWarning
EXPOSE 8080
CMD ["node", "server.mjs"]
