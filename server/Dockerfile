FROM golang:1.26.2 AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -o /icare-server ./cmd/server

FROM debian:bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates && rm -rf /var/lib/apt/lists/*
COPY --from=build /icare-server /usr/local/bin/icare-server
ENV ICARE_LISTEN_ADDR=0.0.0.0:8000 ICARE_DB_PATH=/data/icare.sqlite3
EXPOSE 8000
ENTRYPOINT ["/usr/local/bin/icare-server"]
