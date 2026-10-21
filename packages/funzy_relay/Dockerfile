# Build from the packages/ directory (the relay depends on funzy_core):
#   docker build -f packages/funzy_relay/Dockerfile -t funzy-relay packages
# Run it, naming the server (this is what players see in the app's list):
#   docker run -p 8080:8080 -e SERVER_NAME="My Server" funzy-relay
FROM dart:stable AS build
WORKDIR /src
COPY funzy_core funzy_core
COPY funzy_games funzy_games
COPY funzy_relay funzy_relay
WORKDIR /src/funzy_relay
RUN dart pub get && dart compile exe bin/funzy_relay.dart -o /relay

FROM scratch
COPY --from=build /runtime/ /
COPY --from=build /relay /app/relay
ENV PORT=8080
ENV SERVER_NAME="Funzy Server"
EXPOSE 8080
ENTRYPOINT ["/app/relay"]
