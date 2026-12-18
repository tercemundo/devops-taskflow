MÓDULO 01 · GIT MASTERY

git bisect para localizar una regresion +
versionado con tags
Desafío · 11_bisect_regresion_y_versionado

Objetivo
Resolver el ejercicio git bisect para localizar una regresion + versionado con tags del
módulo 01. El script generador deja el escenario armado; la tarea es completar la consigna y
verificar el resultado.

Escenario
Directorio del escenario

/tmp/lab-git-bisect

Consigna
1. Comprueba que los tests fallan en HEAD (exit code 1): ./run_tests.sh # -> AssertionError: mul
decimal fallo: 12
2. Localiza el commit culpable sin releer 50 commits a mano. Necesitas un commit BUENO:
GOOD=\$(git rev-list --reverse HEAD | sed -n 3p) # el 3ro: 'feat: agregar mul' git bisect start HEAD
\ $GOOD git bisect run ./run_tests.sh -> Git va marcando commits como good/bad y termina con:
<sha> is the first bad commit
3. Inspeccioná esa revision y volvé: git bisect view git bisect reset
4. Arregla el bug en main y commiteá con convención: sed -i 's/return int(a) \\* int(b)/return a * b/'
calc.py git commit -am 'fix(calc): eliminar truncamiento en mul' ./run_tests.sh # -> TESTS OK
5. Versioná con tag ANOTADO (semver): git tag -a v1.1.0 -m 'v1.1.0: fix de mul y soporte de
multiplicacion' git tag -n git describe --tags git log --oneline --decorate -5
6. Verificacion global: git bisect log (si querés ver la sesión anterior) git show v1.1.0 --stat
Cómo se hace: generá el escenario con el script del ejercicio y seguí los pasos de la solución. Cada
bloque de comandos se puede copiar tal cual. Al final, el answers.sh del mismo lab verifica
automáticamente todos los puntos y devuelve 0 sólo si todo está bien.

Solución paso a paso
Paso 1 — confirmar la falla
./run_tests.sh
echo "exit code: $?"

Traceback (most recent call last):
...
AssertionError: mul decimal fallo: 12
exit code: 1

← esperaba 14, obtuvo 12

El bug: el commit perf: "optimizó" mul haciendo int(a) * int(b) , que trunca
los decimales: mul(3.5, 4) devuelve 12 en vez de 14 . El test con enteros
mul(3, 4) sigue pasando, por eso el bug es escurridizo.

Lo que importa para bisect: que el script termine con exit code 1 (falla) o
0 (pasa). Git lee el código, no el texto del error.

Paso 2 — `git bisect` binario
Necesitás 1 commit bueno y 1 malo:
GOOD=$(git rev-list --reverse HEAD | sed -n 3p)
git bisect start HEAD "$GOOD"

# 'feat: agregar mul'

En vez de mirar uno por uno, delegamos la verificación al script de tests:
git bisect run ./run_tests.sh

Salida (recorrido binario de 5 commits → sólo 3 pasos):
Bisecting: 1 revision left to test after this (roughly 1 step)
[4a6e1f0] feat: agregar mul
...
9b2c8d5 is the first bad commit
commit 9b2c8d5...
Author: Alumno DevOps
perf: acelerar mul castando a enteros

Inspeccioná y salí:
git bisect view --stat
git bisect reset
git log --oneline -1

# o git bisect visualize
# OBLIGATORIO: si no, quedás "clavado" en un commit viejo
# volvés a main

Para ver la sesión:
cat "$(git rev-parse --git-path bi/BISECT_LOG)"

# o: git bisect log

### Cómo funciona (por qué es O(log n) )
5 commits → 3 pruebas
100 commits → 7 pruebas
1000 commits → 10 pruebas

Git va descartando media rama en cada paso usando el DAG (no sólo la línea recta: sabe qué
commits son ancestros de cuáles).
### Reglas del modo de evaluación
Exit code del comandoVeredicto 0 commit bueno 1 – 124 commit malo 125 aborta el bisect (el
script se rompió) 126 / 127 no se pudo ejecutar el comando / archivo no encontrado → aborta
Por eso ./run_tests.sh debe ser ejecutable ( chmod +x ) y fallar con código 1, no con exit 125 .
Variantes manuales (sin script):
git bisect start
git bisect bad HEAD
git bisect good 4a6e1f0
# te pregunta: git bisect bad / good / skip (o git bisect view)
git bisect skip
# si un commit no se puede evaluar

Bonus con JUnit/pytest:
git bisect start HEAD "$GOOD"
git bisect run pytest -q tests/

# pytest devuelve 1 ante un fallo → sirve tal cual

Paso 3 — corregir y versionar
# solución: devolver a * b sin castear a int
sed -i 's/return int(a) \* int(b)/return a * b/' calc.py
# (más seguro y legible: editar calc.py a mano)
git diff
git commit -am "fix(calc): eliminar truncamiento en mul"
./run_tests.sh
# → TESTS OK

Tag anotado (semver):
git tag -a v1.1.0 -m "v1.1.0: fix de mul y soporte de multiplicacion"
git tag -n
git describe --tags
git log --oneline --decorate -5

a11c9f4 (HEAD -> main, tag: v1.1.0) fix(calc): eliminar truncamiento en mul
7f3e9a1 chore: actualizar README
...
v1.1.0

### Lightweight vs anotado
git tag v0.1.0-light
git tag -a v1.1.0 -m "..."
git show v1.1.0

# apunta al commit, sin metadata (rápido, pobre)
# objeto TAG con autor, fecha, mensaje, etiqueta firmada
# muestra el tag + el diff

Siempre anotado en producción (permite firmar con -s para releases auditables).

### Convención semver
vMAJOR.MINOR.PATCH
2.0.0 → cambios incompatibles
1.2.0 → funcionalidad nueva, retrocompatible
1.1.1 → corrección de bug

git tag -a v1.1.1 -m "hotfix: ..."
git tag -l 'v1.*'
git tag -l --sort=-v:refname | head
git push origin main --follow-tags
git push origin v1.1.0
git tag -d v1.1.0

# siguiente patch
# filtrar
# ordenados
# sube el commit y sus tags
# sólo el tag
# borrar local

Verificación final
bash 01/soluciones/11_bisect_regresion_y_versionado.answers.sh

Chequea: culpable ≠ HEAD, culpable es el commit perf: , calc.py con return a * b , tests OK, tag
v1.1.0 apuntando a HEAD, sin sesión de bisect activa.
./run_tests.sh
git bisect view 2>/dev/null | head
git describe --tags
git show v1.1.0 --stat

# TESTS OK
# no debe decir "You are currently bisecting"
# v1.1.0

Errores comunes
ProblemaCausaSolución git: 'bisect' is not a git command Git viejo o mal instalado apt install
git / revisar PATH bisect run could not start run_tests.sh sin +x chmod +x run_tests.sh y ruta
relativa al repo Bisect se queda "colgado" en un commit viejoFaltó git bisect reset git bisect
reset (verificá con git status ) Devuelve 125 siempreEl script de test revienta antes de
evaluar set -e + manejar errores adentro good y bad en el mismo commitSHA mal
pasadosVerificá git log --oneline $GOOD y git bisect start HEAD $GOOD El tag no se subió git
push sin --follow-tags git push origin main --follow-tags Tag apunta a un commit
viejoTagueaste con HEAD en otra rama git log --decorate antes de taguear

devops-taskflow · módulo 01 · 11_bisect_regresion_y_versionado

