# Desafío 09 — Java/Maven: pom.xml, Spring Boot, JUnit 5, MockMvc

**Módulo:** 04 — Gitea Actions / CI-CD
**Lab:** 09_lab_java_maven
**Tiempo estimado:** 60 min

---

## Objetivo

Implementar una pipeline completa de CI/CD para una API Java con Spring Boot 3, Maven y Java 21, cubriendo: gestión de dependencias con pom.xml y Bill of Materials de Spring Boot, tests de integración con JUnit 5 y MockMvc, build multi-stage Docker (Maven builder → JRE) y publicación opt-in en registry local.

---

## Contexto

El equipo de backend enterprise requiere validar el stack Java/Maven/Spring Boot para el microservicio de calculadora. Requisitos enterprise:

1. **BOM de Spring Boot**: dependencyManagement centralizado.
2. **JAR ejecutable**: spring-boot-maven-plugin con repackage.
3. **Tests de integración**: JUnit 5 + MockMvc + Spring Boot Test.
4. **Healthcheck nativo**: endpoint /healthz con Spring Boot Actuator.
5. **Build multi-stage**: Maven builder → Eclipse Temurin JRE 21.
5. **Java 21 LTS**: maven-compiler-plugin con release 21.

---

## Requisitos técnicos

### 1. pom.xml (puntos clave)
```xml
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
  <dependency>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-web</artifactId>
  </dependency>
  <dependency>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-actuator</artifactId>
  </dependency>
  <dependency>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-test</artifactId>
    <scope>test</scope>
  </dependency>
</dependencies>

<build>
  <plugins>
    <plugin>
      <groupId>org.springframework.boot</groupId>
      <artifactId>spring-boot-maven-plugin</artifactId>
      <version>${spring-boot.version}</version>
      <executions>
        <execution>
          <goals>
            <goal>repackage</goal>
          </goals>
        </execution>
      </executions>
    </plugin>
    <plugin>
      <groupId>org.apache.maven.plugins</groupId>
      <artifactId>maven-compiler-plugin</artifactId>
      <version>3.13.0</version>
      <configuration>
        <source>21</source>
        <target>21</target>
      </configuration>
    </plugin>
  </plugins>
</build>
```

### 2. Aplicación Spring Boot
- **CalculadoraApplication**: `@SpringBootApplication` main class
- **CalculadoraController**: `@RestController` con endpoints:
  - `GET /healthz` → `{"status":"ok","service":"calculadora-maven"}`
  - `GET /` → info + endpoints
  - `POST /suma` → `{"operacion":"suma","a":...,"b":...,"resultado":...}`
  - `POST /resta` → `{"operacion":"resta","a":...,"b":...,"resultado":...}`

### 3. Tests (`CalculadoraControllerTest.java`)
- `@SpringBootTest` + `@AutoConfigureMockMvc`
- JUnit 5 + MockMvc + Spring Boot Test
- Casos: healthz, root, suma (positivos, negativos), resta (decimales)
- Ejecución: `mvn -B test`

### 4. Dockerfile multi-stage
- **Builder**: `maven:3.9.6-eclipse-temurin-21-alpine`
  - `mvn -B -DskipTests dependency:go-offline package`
- **Final**: `eclipse-temurin:21-jre-alpine`
  - Copia `target/calculadora-maven-1.0.0.jar` → `app.jar`
  - USER 10001:10001, puerto 8080
  - `ENTRYPOINT ["sh","-c","java $JAVA_OPTS -jar app.jar"]`

### 5. Workflow Gitea (`.gitea/workflows/java-maven.yml`)
- `builtin:checkout` + `actions/setup-java@v4` (Temurin 21, cache Maven)
- `mvn -B test` → docker build → smoke test (puerto 8080, 60 intentos x2s)
- Push opt-in: main o dispatch, tag `$GITEA_SHA`, registry `localhost:5000`
- Solo `builtin:checkout` y `actions/setup-java@v4` como `uses`

---

## Entregables

1. Código completo en `/tmp/lab-cicd-java-maven/`
2. Ejecución exitosa:
   ```bash
   bash 04/soluciones/09_lab_java_maven.answers.sh
   ```
3. Modo live opcional:
   ```bash
   RUN_GITEA_LIVE=1 bash 04/soluciones/09_lab_java_maven.answers.sh
   ```
4. Limpieza:
   ```bash
   bash 04/cleanup/09_lab_java_maven.cleanup.sh
   CLEANUP_GITEA_LIVE=1 bash 04/cleanup/09_lab_java_maven.cleanup.sh
   ```

---

## Criterios de evaluación

| Ítem | Peso |
|------|------|
| pom.xml correcto (BOM, repackage, Java 21, Actuator) | 20% |
| Spring Boot app con endpoint /healthz y operaciones | 15% |
| Tests JUnit 5 + MockMvc + Spring Boot Test pasando | 20% |
| Dockerfile multi-stage (Maven builder → JRE 21) | 15% |
| Workflow Gitea: setup-java, cache Maven, builtin:checkout | 15% |
| Smoke test (healthz puerto 8080, suma, resta) | 15% |

---

## Referencias

- [Spring Boot Maven Plugin](https://docs.spring.io/spring-boot/docs/current/maven-plugin/)
- [Spring Boot Testing](https://docs.spring.io/spring-boot/docs/current/reference/htmlsingle/#testing)
- [MockMvc](https://docs.spring.io/spring-framework/reference/testing/spring-mvc-test-framework.html)
- [Maven Docker](https://hub.docker.com/_/maven)
- [Eclipse Temurin](https://adoptium.net/)

---

*Generado automáticamente para el curso DevOps TaskFlow — Módulo 04*