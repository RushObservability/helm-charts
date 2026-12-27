# Use the StrideDB source checkout as the build context, not helm-charts.
FROM rust:1.95.0-slim-bookworm@sha256:d7482085ff5b415f84dba5647ae71606650bdef00db7aeb69f4b3d170c3e4082 AS builder
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential ca-certificates cmake perl pkg-config && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY vendor/raft-proto ./vendor/raft-proto
COPY src ./src
RUN cargo build --locked --release --bin stridedb

FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c
COPY --from=builder /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=builder /src/target/release/stridedb /usr/local/bin/stridedb
USER 999:999
EXPOSE 9428
ENTRYPOINT ["/usr/local/bin/stridedb"]
