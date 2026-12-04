ARG \
  ALPINE_IMAGE=docker.io/library/alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf \
  GOLANG_IMAGE=docker.io/library/golang:1.26.11-alpine3.24@sha256:ecb67f987aa1a57794c91d19ade7ae0209f2f0f5496aaef9e6ae85ddf92d02ab \
  VERSION=1.10.0 \
  REVISION=4c10b2c33ccb476edab5dcc4bf58c090177d6ca3

FROM --platform=$BUILDPLATFORM $GOLANG_IMAGE AS sources
RUN apk add --no-interactive --no-cache git
ENV GOTOOLCHAIN=local GOTELEMETRY=off
WORKDIR /go/src/containernetworking/plugins
ARG REVISION
RUN --mount=source=files/patches,target=/run/patches,ro \
  git -C .. -c advice.detachedHead=false clone --revision "$REVISION" --depth 1 https://github.com/containernetworking/plugins.git \
  && git apply /run/patches/*.patch \
  && go mod vendor


FROM sources AS bins
ARG VERSION TARGETARCH SOURCE_DATE_EPOCH
RUN --mount=type=cache,id=calico-gocache-$TARGETARCH,target=/root/.cache/go-build \
  --network=none \
  CGO_ENABLED=0 GOARCH=$TARGETARCH ./build_linux.sh -trimpath -buildvcs=false \
    -ldflags "-s -w -extldflags -static -X github.com/containernetworking/plugins/pkg/utils/buildversion.BuildVersion=v$VERSION"


FROM $ALPINE_IMAGE AS baselayout
RUN mkdir -p -- /opt/stage/etc/apk \
  && cp -a /etc/apk/repositories /etc/apk/keys /opt/stage/etc/apk \
  && apk add --no-interactive --no-cache --root /opt/stage --initdb \
    alpine-release \
    busybox=1.37.0-r32 \
    busybox-binsh \
  && rm /opt/stage/etc/apk/repositories \
  && install -d -m 1777 /opt/stage/tmp \
  && install -d -m 0700 /opt/stage/root
COPY files/rootfs/ /opt/stage/
COPY src/cni-node /opt/stage/bin/cni-node


FROM scratch
LABEL org.opencontainers.image.licenses="Apache-2.0" \
      org.opencontainers.image.source="https://github.com/k0sproject/cni-node"
COPY --from=baselayout /opt/stage/ /
ARG VERSION
COPY --from=bins /go/src/containernetworking/plugins/bin/ /opt/cni/bin/
ENTRYPOINT ["/bin/cni-node"]
CMD ["install"]
