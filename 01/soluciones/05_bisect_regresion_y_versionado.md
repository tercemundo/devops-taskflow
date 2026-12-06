# Solución — `05_bisect_regresion_y_versionado.sh`

**Setup:** `01/scripts/05_bisect_regresion_y_versionado.sh`
**Respuesta ejecutable:** `01/soluciones/05_bisect_regresion_y_versionado.answers.sh`
**Cleanup:** `01/cleanup/05_bisect_regresion_y_versionado.cleanup.sh`
**Escenario:** `/tmp/lab-git-bisect/taskflow-calc`
**Tema:** localizar una regresión con `git bisect run` y versionar con tags anotados (semver).

---

## 1. Generar el escenario

```bash
bash 01/scripts/05_bisect_regresion_y_versionado.sh
cd /tmp/lab-git-bisect/taskflow-calc
git log --oneline
```

```
7f3e9a1 (HEAD -> main) chore: actualizar README
9b2c8d5 perf: acelerar mul castando a enteros                ← el culpable
4a6e1f0 feat: agregar mul
2d5b7c3 docs: README
1c9a4e8 feat: add y sub
```

**Situación:** 5 commits, los tests fallan en `HEAD`, pero el culpable es el 4.º. A ojo
es legible… con 500 commits no lo es.

---

## 2. Paso 1 — confirmar la falla

```bash
./run_tests.sh
echo "exit code: $?"
```

```
Traceback (most recent call last):
  ...
AssertionError: mul decimal fallo: 12        ← esperaba 14, obtuvo 12
exit code: 1
```

> **El bug:** el commit `perf:` "optimizó" `mul` haciendo `int(a) * int(b)`, que **trunca**
> los decimales: `mul(3.5, 4)` devuelve `12` en vez de `14`. El test con enteros
> `mul(3, 4)` **sigue pasando**, por eso el bug es escurridizo.
>
> **Lo que importa para bisect:** que el script termine con **exit code 1** (falla) o
> **0** (pasa). Git lee el código, no el texto del error.

---

## 3. Paso 2 — `git bisect` binario

Necesitás **1 commit bueno** y **1 malo**:

```bash
GOOD=$(git rev-list --reverse HEAD | sed -n 3p)   # 'feat: agregar mul'
git bisect start HEAD "$GOOD"
```

En vez de mirar uno por uno, delegamos la verificación al script de tests:

```bash
git bisect run ./run_tests.sh
```

Salida (recorrido binario de 5 commits → sólo 3 pasos):

```
Bisecting: 1 revision left to test after this (roughly 1 step)
[4a6e1f0] feat: agregar mul
...
9b2c8d5 is the first bad commit
commit 9b2c8d5...
Author: Alumno DevOps
    perf: acelerar mul castando a enteros
```

Inspeccioná y salí:

```bash
git bisect view --stat     # o git bisect visualize
git bisect reset            # OBLIGATORIO: si no, quedás "clavado" en un commit viejo
git log --oneline -1        # volvés a main
```

Para ver la sesión:

```bash
cat "$(git rev-parse --git-path bi/BISECT_LOG)"   # o: git bisect log
```

### Cómo funciona (por qué es `O(log n)`)

```
5 commits  → 3 pruebas
100 commits → 7 pruebas
1000 commits → 10 pruebas
```

Git va descartando media rama en cada paso usando el DAG (no sólo la línea recta: sabe
qué commits son ancestros de cuáles).

### Reglas del modo de evaluación

| Exit code del comando | Veredicto |
|---|---|
| `0` | commit **bueno** |
| `1` – `124` | commit **malo** |
| `125` | **aborta** el bisect (el script se rompió) |
| `126` / `127` | no se pudo ejecutar el comando / archivo no encontrado → aborta |

Por eso `./run_tests.sh` debe ser **ejecutable** (`chmod +x`) y fallar con código 1,
no con `exit 125`.

Variantes manuales (sin script):

```bash
git bisect start
git bisect bad HEAD
git bisect good 4a6e1f0
# te pregunta: git bisect bad / good / skip  (o git bisect view)
git bisect skip      # si un commit no se puede evaluar
```

Bonus con JUnit/pytest:

```bash
git bisect start HEAD "$GOOD"
git bisect run pytest -q tests/          # pytest devuelve 1 ante un fallo → sirve tal cual
```

---

## 4. Paso 3 — corregir y versionar

```bash
# solución: devolver a * b sin castear a int
sed -i 's/return int(a) \* int(b)/return a * b/' calc.py
# (más seguro y legible: editar calc.py a mano)
git diff
git commit -am "fix(calc): eliminar truncamiento en mul"
./run_tests.sh      # → TESTS OK
```

Tag anotado (semver):

```bash
git tag -a v1.1.0 -m "v1.1.0: fix de mul y soporte de multiplicacion"
git tag -n
git describe --tags
git log --oneline --decorate -5
```

```
a11c9f4 (HEAD -> main, tag: v1.1.0) fix(calc): eliminar truncamiento en mul
7f3e9a1 chore: actualizar README
...
v1.1.0
```

### Lightweight vs anotado

```bash
git tag v0.1.0-light          # apunta al commit, sin metadata (rápido, pobre)
git tag -a v1.1.0 -m "..."    # objeto TAG con autor, fecha, mensaje, etiqueta firmada
git show v1.1.0               # muestra el tag + el diff
```

**Siempre anotado en producción** (permite firmar con `-s` para releases auditables).

### Convención semver

```
vMAJOR.MINOR.PATCH
  2.0.0  → cambios incompatibles
  1.2.0  → funcionalidad nueva, retrocompatible
  1.1.1  → corrección de bug
```

```bash
git tag -a v1.1.1 -m "hotfix: ..."        # siguiente patch
git tag -l 'v1.*'                          # filtrar
git tag -l --sort=-v:refname | head        # ordenados
git push origin main --follow-tags         # sube el commit y sus tags
git push origin v1.1.0                     # sólo el tag
git tag -d v1.1.0                          # borrar local
```

---

## 5. Verificación final

```bash
bash 01/soluciones/05_bisect_regresion_y_versionado.answers.sh
```

Chequea: culpable ≠ HEAD, culpable es el commit `perf:`, `calc.py` con `return a * b`,
tests OK, tag `v1.1.0` apuntando a HEAD, sin sesión de bisect activa.

```bash
./run_tests.sh                          # TESTS OK
git bisect view 2>/dev/null | head       # no debe decir "You are currently bisecting"
git describe --tags                      # v1.1.0
git show v1.1.0 --stat
```

---

## 6. Errores comunes

| Problema | Causa | Solución |
|---|---|---|
| `git: 'bisect' is not a git command` | Git viejo o mal instalado | `apt install git` / revisar PATH |
| `bisect run could not start` | `run_tests.sh` sin `+x` | `chmod +x run_tests.sh` y ruta relativa al repo |
| Bisect se queda "colgado" en un commit viejo | Faltó `git bisect reset` | `git bisect reset` (verificá con `git status`) |
| Devuelve `125` siempre | El script de test revienta antes de evaluar | `set -e` + manejar errores adentro |
| `good` y `bad` en el mismo commit | SHA mal pasados | Verificá `git log --oneline $GOOD` y `git bisect start HEAD $GOOD` |
| El tag no se subió | `git push` sin `--follow-tags` | `git push origin main --follow-tags` |
| Tag apunta a un commit viejo | Tagueaste con HEAD en otra rama | `git log --decorate` antes de taguear |

---

## Ascii-cinema

La corrida completa de este ejercicio quedó grabada:

```bash
~/devops-taskflow-tools/venvs/asciinema/bin/asciinema play 01/soluciones/05_bisect_regresion_y_versionado.cast
```

Muestra el escenario recién generado y la solución ejecutándose paso a paso, con
las verificaciones reales al final. La grabación se acelera o se frena con
`--speed 2` o `--speed 0.5`.

Regenerarla (rehace el escenario desde cero antes de grabar):

```bash
bash scripts/record-lab.sh 01 05_bisect_regresion_y_versionado
```

## 7. Limpieza

```bash
bash 01/cleanup/05_bisect_regresion_y_versionado.cleanup.sh
```

Ejecuta `git bisect reset` (por si quedó activo) y borra `/tmp/lab-git-bisect`.
