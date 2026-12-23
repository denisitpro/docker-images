ARG ALPINE_VERSION
FROM alpine:${ALPINE_VERSION}

ADD entrypoint.sh /usr/local/bin/entrypoint.sh

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
