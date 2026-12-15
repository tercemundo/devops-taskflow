#!/usr/bin/env bash
# ============================================================================
# LAB 09 — Java/Maven: pom.xml, mvn, tests, build multi-stage
# Genera una API de sumas/restas con Spring Boot (mínimo), tests con JUnit,
# build multi-stage con Maven, y push opt-in a registry local (localhost:5000).
# ============================================================================
set -euo pipefail

WORK_DIR="/tmp/lab-cicd-java-maven"
EXPECTED_WORK_DIR="/tmp/lab-cicd-java-maven"
OWNER="09_lab_java_maven"

[[ "$WORK_DIR" == "$EXPECTED_WORK_DIR" ]] || {
  echo "ERROR: ruta inesperada, no se escribe nada: $WORK_DIR" >&2
  exit 1
}
[[ ! -L "$WORK_DIR" ]] || {
  echo "ERROR: WORK_DIR no puede ser un enlace simbólico: $WORK_DIR" >&2
  exit 1
}
if [[ -e "$WORK_DIR" ]]; then
  [[ -d "$WORK_DIR" ]] || {
    echo "ERROR: WORK_DIR existe y no es un directorio: $WORK_DIR" >&2
    exit 1
  }
  actual_owner="$(cat "$WORK_DIR/.taskflow-lab-owner" 2>/dev/null || true)"
  [[ "$actual_owner" == "$OWNER" ]] || {
    echo "ERROR: $WORK_DIR no tiene la guarda de este lab; no se sobrescribe." >&2
    exit 1
  }
fi

rm -rf -- "$WORK_DIR"
mkdir -p "$WORK_DIR/src/main/java/com/taskflow/calculadora" \
         "$WORK_DIR/src/test/java/com/taskflow/calculadora" \
         "$WORK_DIR/.gitea/workflows"
printf '%s\n' "$OWNER" > "$WORK_DIR/.taskflow-lab-owner"
cd "$WORK_DIR"

# --- pom.xml ---
cat <<'EOF' > pom.xml
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0"
         xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 http://maven.apache.org/xsd/maven-4.0.0.xsd">
    <modelVersion>4.0.0</modelVersion>

    <groupId>com.taskflow</groupId>
    <artifactId>calculadora-maven</artifactId>
    <version>1.0.0</version>
    <packaging>jar</packaging>

    <name>TaskFlow CI/CD - Calculadora Maven</name>
    <description>API de sumas y restas con Spring Boot y Maven</description>

    <properties>
        <maven.compiler.source>21</maven.compiler.source>
        <maven.compiler.target>21</maven.compiler.target>
        <project.build.sourceEncoding>UTF-8</project.build.sourceEncoding>
        <spring-boot.version>3.3.5</spring-boot.version>
        <java.version>21</java.version>
    </properties>

    <dependencyManagement>
        <dependencies>
            <dependency>
                <groupId>org.springframework.boot</groupId>
                <artifactId>spring-boot-dependencies</artifactId>
                <version>${spring-boot.version}</version>
                <type>pom</type>
                <scope>import</scope>
            </dependency>
        </dependencies>
    </dependencyManagement>

    <dependencies>
        <!-- Spring Boot Web -->
        <dependency>
            <groupId>org.springframework.boot</groupId>
            <artifactId>spring-boot-starter-web</artifactId>
        </dependency>
        <!-- Spring Boot Actuator para healthcheck -->
        <dependency>
            <groupId>org.springframework.boot</groupId>
            <artifactId>spring-boot-starter-actuator</artifactId>
        </dependency>
        <!-- Tests -->
        <dependency>
            <groupId>org.springframework.boot</groupId>
            <artifactId>spring-boot-starter-test</artifactId>
            <scope>test</scope>
        </dependency>
    </dependencies>

    <build>
        <plugins>
            <!-- Spring Boot Maven Plugin: crea JAR ejecutable -->
            <plugin>
                <groupId>org.springframework.boot</groupId>
                <artifactId>spring-boot-maven-plugin</artifactId>
                <version>${spring-boot.version}</version>
                <configuration>
                    <excludes>
                        <exclude>
                            <groupId>org.springframework.boot</groupId>
                            <artifactId>spring-boot-starter-test</artifactId>
                        </exclude>
                    </excludes>
                </configuration>
                <executions>
                    <execution>
                        <goals>
                            <goal>repackage</goal>
                        </goals>
                    </execution>
                </executions>
            </plugin>
            <!-- Compiler plugin: Java 21 -->
            <plugin>
                <groupId>org.apache.maven.plugins</groupId>
                <artifactId>maven-compiler-plugin</artifactId>
                <version>3.13.0</version>
                <configuration>
                    <source>21</source>
                    <target>21</target>
                    <compilerArgs>
                        <arg>-Xlint:unchecked</arg>
                    </compilerArgs>
                </configuration>
            </plugin>
            <!-- Surefire: ejecuta tests -->
            <plugin>
                <groupId>org.apache.maven.plugins</groupId>
                <artifactId>maven-surefire-plugin</artifactId>
                <version>3.2.5</version>
            </plugin>
        </plugins>
    </build>
</project>
EOF

# --- src/main/java/com/taskflow/calculadora/CalculadoraApplication.java ---
cat <<'EOF' > src/main/java/com/taskflow/calculadora/CalculadoraApplication.java
package com.taskflow.calculadora;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class CalculadoraApplication {
    public static void main(String[] args) {
        SpringApplication.run(CalculadoraApplication.class, args);
    }
}
EOF

# --- src/main/java/com/taskflow/calculadora/CalculadoraController.java ---
cat <<'EOF' > src/main/java/com/taskflow/calculadora/CalculadoraController.java
package com.taskflow.calculadora;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.HashMap;
import java.util.Map;

@RestController
@RequestMapping("/")
public class CalculadoraController {

    @GetMapping("/healthz")
    public ResponseEntity<Map<String, Object>> healthz() {
        Map<String, Object> body = new HashMap<>();
        body.put("status", "ok");
        body.put("service", "calculadora-maven");
        return ResponseEntity.ok(body);
    }

    @GetMapping("/")
    public ResponseEntity<Map<String, Object>> root() {
        Map<String, Object> body = new HashMap<>();
        body.put("service", "calculadora-maven");
        Map<String, String> endpoints = new HashMap<>();
        endpoints.put("suma", "POST /suma {a, b}");
        endpoints.put("resta", "POST /resta {a, b}");
        endpoints.put("health", "GET /healthz");
        body.put("endpoints", endpoints);
        return ResponseEntity.ok(body);
    }

    @PostMapping("/suma")
    public ResponseEntity<Map<String, Object>> suma(@RequestBody OperacionRequest request) {
        double resultado = request.a() + request.b();
        Map<String, Object> body = new HashMap<>();
        body.put("operacion", "suma");
        body.put("a", request.a());
        body.put("b", request.b());
        body.put("resultado", resultado);
        return ResponseEntity.ok(body);
    }

    @PostMapping("/resta")
    public ResponseEntity<Map<String, Object>> resta(@RequestBody OperacionRequest request) {
        double resultado = request.a() - request.b();
        Map<String, Object> body = new HashMap<>();
        body.put("operacion", "resta");
        body.put("a", request.a());
        body.put("b", request.b());
        body.put("resultado", resultado);
        return ResponseEntity.ok(body);
    }

    public record OperacionRequest(double a, double b) {}
}
EOF

# --- src/test/java/com/taskflow/calculadora/CalculadoraControllerTest.java ---
cat <<'EOF' > src/test/java/com/taskflow/calculadora/CalculadoraControllerTest.java
package com.taskflow.calculadora;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.*;

@SpringBootTest
@AutoConfigureMockMvc
class CalculadoraControllerTest {

    @Autowired
    private MockMvc mockMvc;

    @Test
    void healthzDebeDevolverOk() throws Exception {
        mockMvc.perform(get("/healthz"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.status").value("ok"))
                .andExpect(jsonPath("$.service").value("calculadora-maven"));
    }

    @Test
    void rootDebeDevolverInfo() throws Exception {
        mockMvc.perform(get("/"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.service").value("calculadora-maven"))
                .andExpect(jsonPath("$.endpoints.suma").exists())
                .andExpect(jsonPath("$.endpoints.resta").exists());
    }

    @Test
    void sumaConPositivos() throws Exception {
        String json = "{\"a\": 2.5, \"b\": 3.1}";
        mockMvc.perform(post("/suma")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.operacion").value("suma"))
                .andExpect(jsonPath("$.resultado").value(5.6));
    }

    @Test
    void sumaConNegativos() throws Exception {
        String json = "{\"a\": -10, \"b\": 5}";
        mockMvc.perform(post("/suma")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.resultado").value(-5.0));
    }

    @Test
    void resta() throws Exception {
        String json = "{\"a\": 10, \"b\": 4}";
        mockMvc.perform(post("/resta")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.operacion").value("resta"))
                .andExpect(jsonPath("$.resultado").value(6.0));
    }

    @Test
    void restaConDecimales() throws Exception {
        String json = "{\"a\": 5.5, \"b\": 2.2}";
        mockMvc.perform(post("/resta")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(json))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.resultado").value(3.3));
    }
}
EOF

# --- Dockerfile multi-stage Maven ---
cat <<'EOF' > Dockerfile
# ============================================================================
# Multi-stage Maven: build con Maven -> runtime JRE ligero
# ============================================================================
# ---- build stage: compila y empaqueta con Maven ----
FROM maven:3.9.6-eclipse-temurin-21-alpine AS builder

WORKDIR /build
COPY pom.xml .
COPY src ./src
# Descarga dependencias y compila (offline tras primera vez)
RUN mvn -B -DskipTests dependency:go-offline package

# ---- final stage: JRE ligero + JAR ejecutable ----
FROM eclipse-temurin:21-jre-alpine

LABEL org.opencontainers.image.title="taskflow-cicd-java-maven" \
      org.opencontainers.image.description="Spring Boot calculadora con Maven" \
      taskflow.lab="09_lab_java_maven"

RUN addgroup -S -g 10001 app \
 && adduser -S -D -H -u 10001 -G app app

WORKDIR /app

# Copia el JAR ejecutable (repackage de spring-boot-maven-plugin)
COPY --from=builder /build/target/calculadora-maven-1.0.0.jar ./app.jar

ENV JAVA_OPTS="-XX:MaxRAMPercentage=75.0" \
    PORT=8080

USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["sh", "-c", "java $JAVA_OPTS -jar app.jar"]
EOF

# --- .dockerignore ---
cat <<'EOF' > .dockerignore
.git/
.gitea/
.docker-config/
target/
*.class
*.jar
.live-images
.taskflow-lab-owner
Dockerfile
EOF

# --- .gitignore ---
cat <<'EOF' > .gitignore
target/
*.class
*.jar
.docker-config/
.live-images
.taskflow-lab-owner
EOF

# --- Workflow Gitea: mvn test, build, push opt-in ---
cat <<'EOF' > .gitea/workflows/java-maven.yml
name: taskflow-java-maven

on:
  push:
  pull_request:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: ${{ gitea.workflow }}-${{ gitea.ref }}
  cancel-in-progress: true

env:
  REGISTRY: localhost:5000
  IMAGE_REPOSITORY: taskflow/java-maven-calculadora

jobs:
  build-test:
    name: build-test
    runs-on: ubuntu-latest
    timeout-minutes: 30
    steps:
      - name: Descargar el repositorio
        uses: builtin:checkout

      - name: Configurar JDK 21
        uses: actions/setup-java@v4
        with:
          distribution: 'temurin'
          java-version: '21'
          cache: 'maven'

      - name: Ejecutar pruebas con Maven
        shell: bash
        run: mvn -B test

      - name: Construir la imagen con Docker CLI
        shell: bash
        run: |
          set -euo pipefail
          image="$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
          docker build --tag "$image" .

      - name: Smoke test del contenedor
        shell: bash
        run: |
          set -euo pipefail
          image="$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
          container="tf-cicd-maven-${GITHUB_RUN_ID:-local}-${GITHUB_RUN_ATTEMPT:-1}"
          cleanup() { docker rm -f "$container" >/dev/null 2>&1 || true; }
          trap cleanup EXIT
          docker run -d --name "$container" \
            --label taskflow.lab=09_lab_java_maven \
            -p 8080:8080 \
            "$image" >/dev/null
          healthy=0
          for attempt in {1..60}; do
            if curl -sf "http://127.0.0.1:8080/healthz" | grep -q '"status":"ok"'; then
              healthy=1
              break
            fi
            sleep 2
          done
          if [[ "$healthy" != "1" ]]; then
            docker logs --tail 100 "$container" >&2 || true
            exit 1
          fi

      - name: Login y push sólo en main o ejecución manual
        if: >-
          ${{
            (gitea.event_name == 'push' && gitea.ref == 'refs/heads/main') ||
            gitea.event_name == 'workflow_dispatch'
          }}
        shell: bash
        env:
          REGISTRY_USERNAME: ${{ secrets.REGISTRY_USERNAME }}
          REGISTRY_TOKEN: ${{ secrets.REGISTRY_TOKEN }}
        run: |
          set -euo pipefail
          [[ -n "$REGISTRY_USERNAME" && -n "$REGISTRY_TOKEN" ]] || {
            echo "Faltan los secretos locales REGISTRY_USERNAME/REGISTRY_TOKEN" >&2
            exit 1
          }
          logout() { docker logout "$REGISTRY" >/dev/null 2>&1 || true; }
          trap logout EXIT
          printf '%s' "$REGISTRY_TOKEN" | docker login "$REGISTRY" \
            --username "$REGISTRY_USERNAME" --password-stdin
          docker push "$REGISTRY/$IMAGE_REPOSITORY:$GITEA_SHA"
EOF

cat <<EOF
=================================================================
ESCENARIO LISTO EN: $WORK_DIR
Se generaron: pom.xml (Maven, Spring Boot 3.2.5, Java 21),
src/main/java/... (Controller + HealthIndicator), src/test/... (JUnit 5 + MockMvc),
Dockerfile multi-stage (Maven builder -> JRE), .gitea/workflows/java-maven.yml.

CONSIGNA (Java/Maven, pom.xml, mvn test, Spring Boot, JUnit 5):
1. Ejecutá mvn -B test (JUnit 5 + MockMvc + Spring Boot Test).
2. Construí la imagen multi-stage: docker build -t java-maven:local .
3. Verificá que no corre como root (USER 10001:10001).
4. Iniciá el contenedor (puerto 8080) y probá: /healthz, POST /suma, POST /resta.
5. Revisá pom.xml: dependencyManagement (Spring Boot BOM), spring-boot-maven-plugin,
   maven-compiler-plugin (Java 21), spring-boot-starter-actuator.
6. El answers hace mvn test, build, smoke local; RUN_GITEA_LIVE=1 publica y descarga.
=================================================================
EOF