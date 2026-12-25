FROM mcr.microsoft.com/devcontainers/javascript-node:1-22-bookworm

RUN apt-get update && export DEBIAN_FRONTEND=noninteractive \
    && apt-get install -y --no-install-recommends ca-certificates curl jq postgresql-client \
    && apt-get clean && rm -rf /var/lib/apt/lists/*

RUN npm install -g npm@11 supabase@3.4.0
