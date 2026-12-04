# syntax=docker/dockerfile:1.7
# Mule CE (the community runtime, no licence) with the example application deployed.
# Unpacked on the build machine's own architecture: under x86-64 emulation, tar can fail.
FROM --platform=$BUILDPLATFORM eclipse-temurin:17-jre@sha256:d5ba8a33c5ed157816c148ec3010926438430d197cd435324c9ef17fd86df75f AS runtime

# The standalone runtime from MuleSoft's public repository, checked against its published SHA-256.
ADD --checksum=sha256:f66a8fac33918a2ba9c23993e8cc467eeddab80b79029fa0039d0a17851f97a8 \
    https://repository.mulesoft.org/releases/org/mule/distributions/mule-standalone/4.9.0/mule-standalone-4.9.0.tar.gz \
    /tmp/mule.tar.gz

# Without the flush, the last lines wait in the wrapper's buffer and are missing from "docker logs".
RUN mkdir -p /opt/mule && tar -xzf /tmp/mule.tar.gz -C /opt/mule --strip-components=1 \
 && printf '\nwrapper.console.flush=TRUE\n' >> /opt/mule/conf/wrapper.conf

FROM eclipse-temurin:17-jre@sha256:d5ba8a33c5ed157816c148ec3010926438430d197cd435324c9ef17fd86df75f

# The runtime's start script needs ps.
RUN apt-get update \
 && apt-get install -y --no-install-recommends procps \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --home-dir /opt/mule mule

COPY --from=runtime --chown=mule /opt/mule /opt/mule
COPY --chown=mule payments-app/target/payments-app-1.0.0-SNAPSHOT-mule-application.jar /opt/mule/apps/payments-app.jar
COPY --chmod=755 docker/start.sh /usr/local/bin/start-mule

USER mule
EXPOSE 8081
ENTRYPOINT ["/usr/local/bin/start-mule"]
