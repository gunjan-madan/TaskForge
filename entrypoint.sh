#!/bin/sh
# TaskForge container entrypoint
# Runs on every container start: migrate → conditional seed → start server

set -e

echo "→ Running database migrations..."
npx prisma migrate deploy

echo "→ Checking if seed is needed..."
# The seed script is idempotent — it checks for existing data before inserting.
npx prisma db seed

echo "→ Starting TaskForge server..."
exec node server.js
