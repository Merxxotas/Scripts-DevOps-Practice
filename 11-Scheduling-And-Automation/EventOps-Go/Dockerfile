FROM golang:1.26.5-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -o /eventops .

FROM alpine:3.22
RUN addgroup -S eventops && adduser -S -G eventops eventops
WORKDIR /app
COPY --from=build /eventops /usr/local/bin/eventops
COPY rules.json ./
RUN touch sample_config.ini && chown eventops:eventops sample_config.ini
USER eventops
ENTRYPOINT ["eventops"]
CMD ["start", "--host", "0.0.0.0", "--metrics-address", "0.0.0.0:9090", "--log-file", "/tmp/eventops.log"]
