# Solución — `06_lab_marketplace_actions_y_supply_chain.sh`

**Script generador:** `scripts/06_cicd/06_lab_marketplace_actions_y_supply_chain.sh`  
**Escenario creado en:** `/tmp/lab-cicd-marketplace`  
**Tema:** compatibilidad Gitea/GitHub Actions, acciones locales/remotas, Marketplace, pinning, allowlist y permisos mínimos.

> Todo el ejercicio es **offline**. El workflow principal no depende de descargas
> externas; las referencias remotas de `examples/` son fragmentos para análisis,
> nunca se ejecutan ni se clonan. No hay modo live en este lab.

Stack de referencia: Gitea en `localhost:3000`, jobs con label `gitea:3000`,
`runner5-dind` y red `taskflow-gitea-actions-net`.

---

## 1. Generar el escenario

```bash
bash scripts/06_cicd/06_lab_marketplace_actions_y_supply_chain.sh
cd /tmp/lab-cicd-marketplace
find . -maxdepth 5 -type f | sort
```

Estructura principal:

```text
.
├── .actionlint.yml
├── .gitea/
│   ├── workflows/supply-chain.yml
│   └── actions/taskflow-audit/
│       ├── action.yml
│       └── audit.sh
├── tools/validate_actions.py
├── supply-chain-policy.json
├── examples/
│   ├── checkout-comparativo.yml
│   ├── checkout-absoluto-oficial.yml
│   ├── absoluta-local-sha.yml
│   ├── self-no-oficial-sha.yml
│   ├── no-oficial-tag.yml
│   ├── no-oficial-sha.yml
│   └── owner-no-permitido.yml
└── tests/test_validator.sh
```

El generador sólo escribe archivos locales. No ejecuta el workflow, no usa `git`,
no instala actionlint, no clona acciones y no abre conexiones.

---

## 2. Compatibilidad Gitea Actions / GitHub Actions

Gitea Actions adopta gran parte del modelo de GitHub Actions: YAML, triggers,
jobs, steps, contexts, expresiones, variables, secretos y acciones composite. Eso
facilita migrar workflows, pero **no implica equivalencia total**.

En este ejercicio:

- los workflows residen en `.gitea/workflows`;
- `runs-on: ubuntu-latest` selecciona un label local de `runner5-dind`, no una VM de
  GitHub-hosted;
- `${{ github.workflow }}` y `${{ github.ref }}` se mantienen por compatibilidad;
- `permissions: contents: read` limita el `GITEA_TOKEN` automático, siempre dentro
  del máximo permitido por repo/owner;
- `builtin:checkout` es una extensión de **Gitea Runner 5**, no una acción válida
  de GitHub Actions;
- algunas capacidades de GitHub tienen comportamiento distinto o no existen. Hay
  que probar la versión concreta de Gitea/Runner en vez de copiar ciegamente.

**Compatibilidad de versión importante:** `builtin:checkout` se introdujo en
Runner 4 y se usa acá deliberadamente con `runner5-dind`. Runner 6 lo eliminó;
allí habría que migrar a una acción checkout disponible, revisada y pineada. El
workflow de este lab no pretende ser portable a Runner 6 sin ese cambio.

---

## 3. Formas de referenciar una acción

### 3.1 Integrada: `builtin:checkout`

```yaml
- uses: builtin:checkout
```

La implementa el propio Runner 5. No descarga `actions/checkout` y no necesita
Node para ejecutar esa acción; sí necesita `git` en el entorno del job. Reduce la
superficie de supply chain y permite un workflow sin salida a Internet.

No lleva `@v7` ni `@SHA`: su versión es la del runner. Por eso actualizar el
runner también puede cambiar su comportamiento y debe probarse.

### 3.2 Local: `./.gitea/actions/taskflow-audit`

```yaml
- uses: ./.gitea/actions/taskflow-audit
```

La acción viaja en el mismo repo y commit que el workflow. No requiere `@ref` ni
descarga. El lab exige que esté bajo `.gitea/actions` y tenga exactamente un
`action.yml` o `action.yaml`.

Su metadata es una acción **composite**:

```yaml
runs:
  using: composite
  steps:
    - shell: bash
      env:
        TASKFLOW_ACTION_ROOT: ${{ github.action_path }}
      run: |
        set -euo pipefail
        bash "$TASKFLOW_ACTION_ROOT/audit.sh"
```

`github.action_path` identifica el directorio materializado de la acción. El
script ejecuta el validador con Python ya presente; no instala paquetes ni invoca
red. “Local” no significa automáticamente “segura”: también hay que revisar el
script y proteger los cambios del repo.

### 3.3 Relativa a la fuente por defecto

```yaml
- uses: actions/checkout@v7
- uses: taskflow-labs/audit-demo@0123456789abcdef0123456789abcdef01234567
```

Una referencia `owner/repo[/path]@ref` no incluye host. El runner la resuelve
según `[actions].DEFAULT_ACTIONS_URL`:

- `github`: usa `https://github.com`;
- `self`: usa la propia instancia Gitea.

Con la configuración documentada en este lab:

```ini
[actions]
DEFAULT_ACTIONS_URL=self
```

`actions/checkout@v7` busca un repo **`actions/checkout` en la instancia local**.
Si no existe un mirror con ese nombre, falla. Además, ese mirror es una copia
administrada localmente: no hereda mágicamente la confianza del repo oficial de
GitHub. El validador estricto, por eso, lo clasifica como no oficial y exige SHA.

El bloque `ini` es explicativo; el lab **no edita ni reinicia** la configuración
real de Gitea.

### 3.4 URL absoluta y prefijo `self:`

```yaml
- uses: https://github.com/actions/checkout@v7
- uses: http://localhost:3000/taskflow-labs/audit-demo@0123456789abcdef0123456789abcdef01234567
- uses: self:taskflow-labs/audit-demo@0123456789abcdef0123456789abcdef01234567
```

Una URL absoluta fija explícitamente el host y puede seleccionar GitHub aunque el
default sea `self`; por tanto puede provocar una descarga externa. `self:` fija la
instancia actual sin escribir su URL.

El validador permite HTTPS para hosts allowlisted y HTTP sólo para los nombres
locales declarados. Rechaza credenciales en la URL, query/fragment, hosts y owners
desconocidos. Estos ejemplos son ficticios: validar el formato **no abre la URL ni
demuestra que el repo exista**.

---

## 4. Marketplace no es una garantía de seguridad

GitHub Marketplace es un catálogo de descubrimiento. Una insignia, muchas estrellas
o un publisher conocido no sustituyen revisar:

- dueño y repositorio real de la acción;
- código del commit que se ejecutará, incluidas acciones anidadas;
- releases y posibilidad de mover tags;
- permisos de `GITEA_TOKEN`/`GITHUB_TOKEN` y secretos accesibles;
- conexiones de red, descargas adicionales e imágenes por tag;
- licencia, mantenimiento, firmas/provenance y proceso de actualización.

Con `DEFAULT_ACTIONS_URL=self`, una organización puede mantener un “marketplace”
interno de mirrors Gitea. Eso mejora control de disponibilidad y origen, pero el
proceso de mirror debe ser explícito: fuente aprobada, commit revisado, sincronización
controlada y protección contra sobrescrituras.

El workflow principal evita por completo Marketplace: sólo usa el builtin y una
acción local.

---

## 5. Tags versus SHA de commit

```yaml
# Referencia movible: v7 puede apuntar a otro commit en el futuro.
- uses: taskflow-labs/audit-demo@v1

# Pin completo: identifica un contenido de commit concreto.
- uses: taskflow-labs/audit-demo@0123456789abcdef0123456789abcdef01234567
```

Un tag o rama es cómodo para actualizaciones, pero cambia lo que ejecutará el próximo
run sin modificar tu workflow. Un SHA completo de 40 hex (o 64 en repos SHA-256)
fija la revisión revisada. Un SHA corto no se acepta: aumenta ambigüedad y facilita
errores de pinning.

El SHA no es un certificado de seguridad ni elimina todos los riesgos:

- el commit ya puede contener código malicioso;
- el repo/mirror puede desaparecer y afectar disponibilidad;
- el action puede descargar más recursos sin pinning;
- una actualización legítima requiere revisar y cambiar el SHA deliberadamente.

Por eso el proceso correcto es **revisar → pinear → probar → actualizar con diff**,
no sólo reemplazar `v1` por cualquier hash.

---

## 6. Allowlist y permisos mínimos

`supply-chain-policy.json` declara:

- `default_actions_url: self`;
- hosts permitidos: `github.com`, `localhost:3000`, `gitea:3000`;
- HTTP sólo para nombres locales;
- owners permitidos: `actions`, `github`, `taskflow-labs`;
- owners oficiales sólo cuando la fuente real es `github.com`;
- único builtin permitido: `checkout`;
- acciones `docker://` deshabilitadas.

Es una **política de repo ejercitable en CI**, no una afirmación de que Gitea la
aplique globalmente. La defensa real combina esta validación con mirrors,
protección de ramas, revisión, permisos de runner y control de red.

El workflow declara:

```yaml
permissions:
  contents: read
```

Eso basta para checkout y leer archivos. No hay `packages: write`, `actions: write`
ni `write-all`. Una acción de terceros corre con el token y secretos que le des;
el pinning y el allowlist no sustituyen el principio de menor privilegio. Los
límites del owner/repo pueden reducir aún más el token efectivo.

---

## 7. Workflow sin descargas externas

`.gitea/workflows/supply-chain.yml` tiene tres pasos:

1. `builtin:checkout` materializa el commit sin descargar una acción.
2. `./.gitea/actions/taskflow-audit` ejecuta la acción composite local.
3. Un step shell vuelve a validar el workflow en modo estricto y muestra una marca
   final de éxito.

Además, es manual (`workflow_dispatch`), tiene timeout, concurrencia y
`contents: read`. No contiene `actions/...`, URLs absolutas, `self:` remoto,
`docker://`, `curl`, `wget`, `git clone` ni `docker pull`.

Ejecutar el workflow no es necesario para aprobar el ejercicio; la respuesta
valida todos sus archivos estáticamente.

---

## 8. Validador Python propio

Uso general:

```bash
cd /tmp/lab-cicd-marketplace
python3 tools/validate_actions.py --root . --strict
```

Sin archivos explícitos revisa `.gitea/workflows/*` y las metadata de
`.gitea/actions/*`. También admite una lista:

```bash
python3 tools/validate_actions.py --root . --strict \
  .gitea/workflows/supply-chain.yml \
  examples/no-oficial-sha.yml
```

Reglas principales:

| Referencia | Resultado |
|---|---|
| `builtin:checkout` | Aceptada por allowlist de Runner 5 |
| `./.gitea/actions/...` | Aceptada si la metadata local existe y queda dentro del root |
| No oficial con tag/rama | Warning en modo normal; **error con `--strict`** |
| No oficial con SHA de 40/64 hex | Aceptada si owner/host están allowlisted |
| Oficial `actions`/`github` en `github.com` con tag | Permitida como excepción, con warning y recomendación SHA |
| Mismo owner en mirror `self` | No se considera oficial; en strict requiere SHA |
| Owner/host fuera de allowlist | Error, incluso con SHA |
| `docker://` | Error por política offline |
| Workflow sin `permissions` en strict | Error |
| Scope `write` | Error |

El validador usa únicamente biblioteca estándar. No importa un cliente HTTP, no
hace DNS, no llama `subprocess`, no resuelve refs y no clona acciones. Su scanner
de `uses:` está pensado para estos archivos controlados; **no reemplaza un parser
YAML ni actionlint**. Tampoco prueba que un SHA exista: eso requeriría una etapa
separada, explícita y con red.

### Casos de prueba incluidos

```bash
# Pasa: SHA no oficial + allowlist.
python3 tools/validate_actions.py --root . --strict examples/no-oficial-sha.yml

# Pasa con warning: checkout oficial absoluto con tag.
python3 tools/validate_actions.py --root . --strict \
  examples/checkout-absoluto-oficial.yml

# Falla: v1 no es un SHA.
python3 tools/validate_actions.py --root . --strict examples/no-oficial-tag.yml

# Falla: el SHA no compensa un owner desconocido.
python3 tools/validate_actions.py --root . --strict examples/owner-no-permitido.yml
```

`tests/test_validator.sh` comprueba tanto los pases como los fallos esperados.

---

## 9. `actionlint` compatible, sin ocultar toda la regla

`actionlint` entiende GitHub Actions, pero no conoce `builtin:` ni el label local.
El escenario declara `gitea:3000` en `.actionlint.yml`. La respuesta ejecuta, si
la herramienta ya está instalada:

```bash
cd /tmp/lab-cicd-marketplace
actionlint -color never \
  -ignore 'specifying action "builtin:checkout" in invalid format.*' \
  .gitea/workflows/supply-chain.yml
```

La excepción es deliberadamente estrecha: sólo ignora el error de formato de esa
acción integrada. YAML, expresiones, permisos, otros `uses` y la metadata de la
acción local siguen validándose. No se reemplaza `builtin:checkout` por otra
acción ni se descarga nada para “hacer pasar” el linter.

Para exigirlo:

```bash
REQUIRE_ACTIONLINT=1 \
  bash soluciones/06_cicd/06_lab_marketplace_actions_y_supply_chain.answers.sh
```

Sin `actionlint`, el modo normal emite un aviso y mantiene los checks Python;
nunca lo instala automáticamente.

---

## 10. `actions/checkout@v7` versus `builtin:checkout`

| Criterio | `actions/checkout@v7` | `builtin:checkout` |
|---|---|---|
| Origen | Repo remoto de acción | Código integrado en Runner 5 |
| Con `DEFAULT_ACTIONS_URL=self` | Necesita mirror local `actions/checkout` | No necesita mirror |
| Descarga de acción | Sí, salvo caché/provisión equivalente | No |
| Runtime de la acción | Puede requerir Node y recursos adicionales | No requiere Node para checkout; sí `git` |
| Referencia | Tag movible `@v7`; se puede cambiar por SHA | Hereda versión del runner |
| Portabilidad | GitHub/Gitea, según disponibilidad de la acción | Específico de Runner 4/5; removido en Runner 6 |
| Política estricta del lab | Oficial con tag sólo en `github.com`; mirror self exige SHA | Aceptado por allowlist |

**Aceptá `builtin:checkout`** cuando el objetivo sea un checkout estándar en
`runner5-dind`, se quiera evitar red/Node y se controle la versión del runner. Es
la elección de este workflow offline.

**Aceptá `actions/checkout@v7`** sólo después de verificar origen y disponibilidad:
por ejemplo, necesitás comportamiento compatible con GitHub/Runner 6 o inputs no
cubiertos por tu builtin, y tenés un mirror oficial administrado o permitís GitHub.
Para mayor garantía, usá el SHA del commit revisado en vez del tag. Con `self`, un
tag como `v7` en el mirror no supera el modo estricto de este lab.

El archivo `examples/checkout-comparativo.yml` permite analizar ambas referencias
sin ejecutarlas. La respuesta comprueba que la variante remota falle en strict por
ser un mirror con tag, mientras el builtin permanece aceptado.

---

## 11. Respuesta ejecutable y limpieza

Respuesta completa, siempre offline:

```bash
bash soluciones/06_cicd/06_lab_marketplace_actions_y_supply_chain.answers.sh
```

Realiza `bash -n`, compilación estática de Python, tests de referencias, modo
estricto, actionlint opcional y comprobaciones de no descargas/permisos. No existe
una fase live ni se consulta el runtime de credenciales.

Limpieza:

```bash
bash cleanup/06_cicd/06_lab_marketplace_actions_y_supply_chain.cleanup.sh
```

Es idempotente y elimina únicamente `/tmp/lab-cicd-marketplace` si conserva su
marca de propiedad. Incluye reportes de `state/`; no toca repositorios, acciones,
runners, imágenes, cachés, redes, `06_github_actions` ni otros laboratorios.
