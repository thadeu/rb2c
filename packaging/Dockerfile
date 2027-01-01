# The image that gives rb2c to other images. It has one file, and no system:
#
#   COPY --from=ghcr.io/thadeu/rb2c /rb2c /usr/local/bin/rb2c
#
# The context is the folder of `make dist`, or the one that the release makes, with linux-arm64/rb2c and linux-amd64/rb2c.
FROM scratch

ARG TARGETARCH
COPY linux-$TARGETARCH/rb2c /rb2c
