# ============================================
# Stage 1: Build native image with GraalVM
# ============================================
FROM ghcr.io/graalvm/native-image-community:21 AS builder

RUN microdnf install -y maven findutils && microdnf clean all

WORKDIR /build

# Copy pom first for dependency caching
COPY pom.xml ./
RUN mvn dependency:resolve -DskipTests -q

# Copy source code
COPY src ./src

# Build native image
# Disable Eureka and cloud discovery during AOT processing (no network in Docker build)
RUN mvn -Pnative native:compile -DskipTests -e \
  -Dspring-boot.aot.jvmArguments="\
  -Deureka.client.enabled=false \
  -Dspring.cloud.discovery.enabled=false \
  -Dspring.cloud.config.enabled=false"

# ============================================
# Stage 2: Minimal runtime image
# ============================================
FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends wget && rm -rf /var/lib/apt/lists/*
RUN groupadd -g 1000 appuser && useradd -u 1000 -g appuser -s /bin/false appuser

WORKDIR /app

# Copy native binary from builder
COPY --from=builder /build/target/config-server ./config-server

# Copy config files (needed at runtime for classpath resources)
COPY --from=builder /build/src/main/resources/ ./config-resources/

RUN chown -R appuser:appuser /app
USER appuser

EXPOSE 8888

HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3 \
  CMD wget --no-verbose --tries=1 --spider http://localhost:8888/actuator/health || exit 1

ENTRYPOINT ["./config-server"]
