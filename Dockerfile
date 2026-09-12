ARG TERRAFORM_VERSION=1.15.9
ARG NIX_VERSION=2.31.2
ARG JQ_VERSION=1.8.1

FROM hashicorp/terraform:${TERRAFORM_VERSION} AS terraform
FROM ghcr.io/jqlang/jq:${JQ_VERSION} AS jq
FROM nixos/nix:${NIX_VERSION}

COPY --from=terraform /bin/terraform /usr/local/bin/terraform
COPY --from=jq /jq /usr/local/bin/jq
COPY scripts/terraform-entrypoint.sh /usr/local/bin/terraform-entrypoint
RUN chmod 0755 /usr/local/bin/terraform-entrypoint

ENV PATH="/usr/local/bin:${PATH}" \
    SSL_CERT_FILE="/etc/ssl/certs/ca-bundle.crt" \
    NIX_SSL_CERT_FILE="/etc/ssl/certs/ca-bundle.crt" \
    CURL_CA_BUNDLE="/etc/ssl/certs/ca-bundle.crt" \
    GIT_SSL_CAINFO="/etc/ssl/certs/ca-bundle.crt" \
    TF_IN_AUTOMATION="true" \
    TF_INPUT="false" \
    CHECKPOINT_DISABLE="1"

WORKDIR /workspace

ENTRYPOINT ["terraform-entrypoint"]
CMD ["--help"]