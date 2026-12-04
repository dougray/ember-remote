# Ember Relay: build with the JDK, run on the JRE as a non-root user.
FROM eclipse-temurin:17-jdk-jammy AS build
WORKDIR /src
COPY gradlew settings.gradle build.gradle ./
COPY gradle gradle
COPY adb adb
COPY server server
RUN ./gradlew --no-daemon -q :server:installDist

FROM eclipse-temurin:17-jre-jammy
RUN useradd --system --uid 10001 --home-dir /data relay && mkdir -p /data && chown relay /data
COPY --from=build /src/server/build/install/server /opt/ember-relay
USER relay
ENV EMBER_RELAY_DATA=/data EMBER_RELAY_PORT=47810
EXPOSE 47810
VOLUME /data
ENTRYPOINT ["/opt/ember-relay/bin/server"]
