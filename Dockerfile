# syntax=docker/dockerfile:1
#
# scopes-azure-app worker image: the Azure App Service scope built on the gRPC
# worker bridge. The bridge dials the agent and runs the bash entrypoint on
# each package-exec action; this image adds the tooling the scope's steps call
# and bakes the scope in.
FROM public.ecr.aws/nullplatform/scopes/worker-bridge:2.0.11

USER root

# az comes from pip (Alpine has no azure-cli package). The scope uses it for
# the login, slot swaps and traffic routing; everything else is tofu or REST.
RUN apk add --no-cache py3-pip \
    && pip3 install --no-cache-dir --break-system-packages azure-cli \
    && az version

# OpenTofu runs the scope's modules (azure-apps/deployment/modules).
ARG TOFU_VERSION=1.13.11
ARG TARGETARCH
RUN curl -fsSL "https://github.com/opentofu/opentofu/releases/download/v${TOFU_VERSION}/tofu_${TOFU_VERSION}_linux_${TARGETARCH}.tar.gz" \
      | tar -xz -C /usr/local/bin tofu \
    && tofu version

# --chown so the tree belongs to the runtime uid: np chmods the action script
# in place, and a root-owned tree would be read-only for the non-root user.
COPY --chown=10001:10001 . /app/pkg
ENV NP_PACKAGE_NAME=scopes-azure-app \
    NP_SERVICE_PATH=/app/pkg/azure-apps \
    NP_SCOPE_ENTRYPOINT=/app/pkg/entrypoint

# The RUN steps above ran as root with HOME=/home/app, so az and tofu left
# root-owned config dirs there that the runtime user could not write to.
RUN chown -R 10001:10001 /home/app

# Numeric on purpose: admission with runAsNonRoot resolves USER to a numeric
# id to prove it is not root, and a name does not satisfy that check.
USER 10001:10001
