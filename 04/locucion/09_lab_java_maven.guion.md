# Guion — `09_lab_java_maven` (video con voz)

> Guion para narrar el video del lab. Prosa natural, **sin comandos ni
> bloques de código**: es lo que lee la voz (propia o IA). Cada sección
> corresponde a un paso del video.

## 1. Qué vamos a ver

Laboratorio nueve: Java con Maven y Spring Boot. El objetivo es ver el
ciclo completo de desarrollo Java moderno: gestión de dependencias con
Maven usando el Bill of Materials de Spring Boot, tests de integración
con JUnit 5 y MockMvc, build multi-stage Docker (Maven builder → JRE
ligero) y publicación opt-in en registry local. La API es una calculadora
de sumas y restas con endpoint de salud.

## 2. La solución paso a paso

La solución ejecuta mvn test, que compila, descarga dependencias y corre
los tests JUnit 5 con MockMvc, validando el endpoint de salud, las
operaciones de suma y resta. El workflow de Gitea Actions usa
builtin:checkout, actions/setup-java con Temurin 21 y cache de Maven,
mvn test, y build multi-stage: etapa builder con Maven que descarga
dependencias offline y empaqueta el JAR ejecutable con spring-boot-maven-plugin, y etapa final con Eclipse Temurin JRE 21 alpine que copia solo el JAR. El smoke test levanta el contenedor en puerto 8080 y verifica el endpoint de salud, POST /suma y POST /resta. En modo opt-in publica en el registry local y descarga el tag único.

## 3. Verificación y cierre

Las verificaciones confirman que mvn test pasa con JUnit 5 y MockMvc, el
workflow usa builtin:checkout y setup-java con cache de Maven, el pom.xml
tiene dependencyManagement con Spring Boot BOM, spring-boot-maven-plugin
para JAR ejecutable, maven-compiler-plugin para Java 21, y
spring-boot-starter-actuator para healthchecks. La imagen multi-stage
corre como usuario no root y el smoke test valida los endpoints en puerto
8080. Con esto cubrimos los tres build managers principales: pip, npm y
Maven.
