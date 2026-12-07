#!/usr/bin/env python3
"""
Genera el PDF de desafío de un lab: consigna + solución.

Contenido:
  1. Cabecera con el tema y el nombre del lab.
  2. Escenario que deja armado el script generador.
  3. Consigna: los pasos del bloque CONSIGNA del script.
  4. Solución: la guía del .md, sin la sección de limpieza ni el ascii-cinema.
  5. Verificación: que el answers.sh comprueba cada punto.

Fuentes (todas del repo, nada inventado):
  <mod>/scripts/<lab>.sh          -> consigna y datos del escenario
  <mod>/soluciones/<lab>.md       -> pasos de la solución

Salida: HTML intermedio -> PDF con Chrome headless.
"""
import html
import re
import subprocess
import sys
from pathlib import Path

TITULOS_MODULO = {
    "01": "Git Mastery",
    "02": "Docker & Compose",
    "03": "Kubernetes",
    "04": "Gitea Actions / CI-CD",
    "05": "Infrastructure as Code",
    "06": "Helm y GitOps",
    "07": "HashiCorp Vault",
    "08": "Proyecto integrador",
    "09": "Observabilidad",
}


# --------------------------------------------------------------------------
# Extracción desde el script
# --------------------------------------------------------------------------
def extraer_consigna(texto: str) -> list[tuple[int, str]]:
    """Devuelve la consigna como (sangria, texto).

    El bloque CONSIGNA del script viene partido en varias líneas por el ancho
    de la terminal: un paso largo ocupa dos 'echo'. Hay que volver a unirlas,
    si no en el PDF aparecen como viñetas sueltas.

    Reglas:
      - línea que arranca con "N." -> paso nuevo
      - línea que arranca con "-" o "*" -> sub-viñeta
      - cualquier otra -> continuación del paso/sub-viñeta anterior
    """
    lineas = texto.splitlines()
    ini = next((i for i, ln in enumerate(lineas) if "CONSIGNA" in ln), None)
    if ini is None:
        return []

    crudas = []
    for ln in lineas[ini:]:
        s = ln.strip()
        if "=====" in s:
            break
        m = re.match(r'^echo\s+"(\s*)(.*)"\s*$', s)
        if not m:
            continue
        sangria, txt = len(m.group(1)), m.group(2)
        if txt.startswith("CONSIGNA"):
            continue
        crudas.append((sangria, txt))

    # Unir continuaciones.
    unidas: list[tuple[int, str]] = []
    for sangria, txt in crudas:
        es_paso = re.match(r'^\d+\.\s', txt)
        es_vineta = re.match(r'^[-*]\s', txt)
        if es_paso or es_vineta:
            unidas.append((sangria, txt.rstrip()))
        elif unidas:
            # Continuación: se pega a la anterior con un espacio.
            s_prev, t_prev = unidas[-1]
            unidas[-1] = (s_prev, f"{t_prev} {txt.strip()}")
        else:
            unidas.append((sangria, txt.rstrip()))
    return unidas


def extraer_titulo(texto: str) -> str:
    m = re.search(r'echo\s+"CONSIGNA\s*\((.*?)\)', texto)
    return m.group(1).strip() if m else ""


def extraer_variables(texto: str) -> dict:
    return {m.group(1): m.group(2)
            for m in re.finditer(r'^([A-Z_][A-Z0-9_]*)="([^"$]*)"', texto, re.MULTILINE)}


def expandir(txt: str, vars_: dict) -> str:
    return re.sub(r'\$\{?([A-Z_][A-Z0-9_]*)\}?', lambda m: vars_.get(m.group(1), m.group(0)), txt)


def extraer_escenario(texto: str) -> dict:
    datos = {}
    m = re.search(r'^WORK_DIR="([^"]+)"', texto, re.MULTILINE)
    if m:
        datos["Directorio del escenario"] = m.group(1)
    m = re.search(r'^NS="([^"]+)"', texto, re.MULTILINE)
    if m:
        datos["Namespace"] = m.group(1)

    candidatas = set()
    for pat in (
        r'docker\s+(?:run|pull|push|tag)\b[^\n]*?\b([a-z0-9][a-z0-9._/-]*:[0-9][\w.-]*)',
        r'image:\s*([a-z0-9][a-z0-9._/-]*:[0-9][\w.-]*)',
        r'FROM\s+([a-z0-9][a-z0-9._/-]*:[0-9][\w.-]*)',
    ):
        for m in re.finditer(pat, texto, re.MULTILINE):
            img = m.group(1)
            if re.fullmatch(r'[a-z]+:\d{2,5}', img) and not img.startswith(("localhost", "127.0.0.1")):
                continue
            candidatas.add(img)
    if candidatas:
        datos["Imágenes"] = ", ".join(sorted(candidatas))
    return datos


# --------------------------------------------------------------------------
# Extracción desde el .md (solución)
# --------------------------------------------------------------------------
def extraer_solucion(md: str) -> list[tuple[str, str]]:
    """Devuelve [(titulo_seccion, cuerpo_markdown)] sin Limpieza ni Ascii-cinema."""
    secciones = []
    actual_t, actual_c = None, []
    for ln in md.splitlines():
        m = re.match(r'^(##\s+(?:\d+\.\s*)?(.+))$', ln)
        if m:
            if actual_t is not None:
                secciones.append((actual_t, "\n".join(actual_c)))
            actual_t, actual_c = m.group(2).strip(), []
            continue
        if actual_t is not None:
            actual_c.append(ln)
    if actual_t is not None:
        secciones.append((actual_t, "\n".join(actual_c)))

    descartar = ("Limpieza", "Ascii-cinema")
    return [(t, c) for t, c in secciones if not t.startswith(descartar)]


def md_a_html(md: str) -> str:
    """Conversor mínimo: bloques ```, listas, tablas, blockquote y párrafos."""
    out = []
    en_codigo = False
    buffer_codigo = []

    def cerrar_codigo():
        nonlocal buffer_codigo
        if buffer_codigo:
            code = html.escape("\n".join(buffer_codigo))
            out.append(f'<pre><code>{code}</code></pre>')
            buffer_codigo = []

    for ln in md.splitlines():
        if ln.strip().startswith("```"):
            if en_codigo:
                cerrar_codigo()
                en_codigo = False
            else:
                en_codigo = True
            continue
        if en_codigo:
            buffer_codigo.append(ln)
            continue

        s = ln.rstrip()
        # Separadores horizontales del markdown: no aportan nada en el PDF.
        if re.fullmatch(r'\s*(?:-{3,}|\*{3,}|_{3,})\s*', s):
            continue
        if not s.strip():
            out.append("")
        elif s.lstrip().startswith(">"):
            txt = html.escape(s.lstrip()[1:].strip())
            txt = re.sub(r"`([^`]+)`", r"<code>\1</code>", txt)
            txt = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", txt)
            out.append(f'<blockquote>{txt}</blockquote>')
        elif re.match(r'^\|.*\|$', s.strip()):
            if re.match(r'^\|[\s:|-]+\|$', s.strip()):
                continue
            celdas = [c.strip() for c in s.strip().strip("|").split("|")]
            out.append("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in celdas) + "</tr>")
        elif re.match(r'^\s*[-*]\s+', s):
            out.append(f"<li>{inline(re.sub(r'^\s*[-*]\s+', '', s))}</li>")
        else:
            out.append(f"<p>{inline(s.strip())}</p>")

    if en_codigo:
        cerrar_codigo()
    # Unir párrafos: las líneas sueltas consecutivas forman un solo <p>.
    return _unir_parrafos("\n".join(out))


def _unir_parrafos(html_txt: str) -> str:
    """Fusiona <p>...</p> consecutivos separados por línea en blanco."""
    lineas = html_txt.split("\n")
    salida = []
    buffer = []
    for ln in lineas:
        if ln.startswith("<p>") and ln.endswith("</p>"):
            buffer.append(ln[3:-4])
        else:
            if buffer:
                salida.append("<p>" + " ".join(buffer) + "</p>")
                buffer = []
            salida.append(ln)
    if buffer:
        salida.append("<p>" + " ".join(buffer) + "</p>")
    return "\n".join(salida)


def inline(txt: str) -> str:
    t = html.escape(txt)
    t = re.sub(r"`([^`]+)`", r"<code>\1</code>", t)
    t = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", t)
    # Cursivas: *texto* (pero no dentro de un ** ya convertido).
    t = re.sub(r"(?<!\*)\*([^*\n]+)\*(?!\*)", r"<em>\1</em>", t)
    return t


def formatear_paso(txt: str) -> str:
    partes, ultimo = [], 0
    for m in re.finditer(r"(`[^`]+`|\$[A-Z_][A-Z0-9_]*)", txt):
        partes.append(html.escape(txt[ultimo:m.start()]))
        frag = m.group(1)
        partes.append(f"<code>{html.escape(frag[1:-1] if frag.startswith('`') else frag)}</code>")
        ultimo = m.end()
    partes.append(html.escape(txt[ultimo:]))
    return "".join(partes)


CSS = """
  @page { size: A4; margin: 16mm 15mm 18mm; }
  body { font-family: "DejaVu Sans", sans-serif; font-size: 10pt; line-height: 1.42;
         color: #1a1a1a; }
  .cab { border-bottom: 3px solid #1f6feb; padding-bottom: 8px; margin-bottom: 16px; }
  .mod { font-size: 8.5pt; color: #57606a; letter-spacing: .08em;
         text-transform: uppercase; }
  h1 { font-size: 19pt; margin: 4px 0 2px; color: #0b2a52; }
  .sub { font-size: 9.5pt; color: #57606a; }
  h2 { font-size: 12pt; margin: 18px 0 7px; color: #1f6feb;
       border-bottom: 1px solid #d0d7de; padding-bottom: 3px;
       page-break-after: avoid; }
  h3 { font-size: 10.5pt; margin: 13px 0 5px; color: #0b2a52;
       page-break-after: avoid; }
  ul, ol { padding-left: 20px; margin: 6px 0; }
  li { margin-bottom: 6px; }
  ul.pasos { list-style: none; padding-left: 2px; }
  ul.pasos li { margin-bottom: 8px; }
  ul.sub { margin: 5px 0 5px 16px; padding-left: 16px; }
  ul.sub li { margin-bottom: 3px; font-size: 9.4pt; }
  table { border-collapse: collapse; width: 100%; margin: 8px 0; }
  th, td { text-align: left; padding: 5px 9px; border: 1px solid #d0d7de;
           font-size: 9pt; }
  th { background: #f6f8fa; }
  code { font-family: "DejaVu Sans Mono", monospace; font-size: 8.7pt;
         background: #f6f8fa; padding: 1px 3px; border-radius: 3px; }
  pre { background: #f6f8fa; border: 1px solid #d0d7de; border-radius: 4px;
        padding: 8px 10px; font-family: "DejaVu Sans Mono", monospace;
        font-size: 8.2pt; line-height: 1.32; white-space: pre-wrap;
        word-break: break-word; page-break-inside: avoid; }
  pre code { background: none; padding: 0; font-size: inherit; }
  blockquote { margin: 7px 0; padding: 7px 11px; background: #fff8c5;
               border-left: 4px solid #d4a72c; font-size: 9.2pt; }
  blockquote p { margin: 0; }
  .nota { background: #ddf4ff; border-left: 4px solid #1f6feb; padding: 9px 12px;
          font-size: 9.2pt; margin: 13px 0; }
  footer { margin-top: 22px; padding-top: 7px; border-top: 1px solid #d0d7de;
           font-size: 7.8pt; color: #57606a; }
  .salto { page-break-before: always; }
"""


def formatear_consigna(consigna: list[tuple[int, str]]) -> str:
    """Arma la lista de la consigna respetando las sub-viñetas."""
    partes = []
    en_sub = False
    for sangria, txt in consigna:
        es_sub = sangria > 0 or re.match(r'^\s*[-*]\s', txt)
        if es_sub:
            if not en_sub:
                partes.append('<ul class="sub">')
                en_sub = True
            partes.append(f"<li>{formatear_paso(re.sub(r'^[-*]\s+', '', txt))}</li>")
        else:
            if en_sub:
                partes.append("</ul>")
                en_sub = False
            partes.append(f"<li>{formatear_paso(txt)}</li>")
    if en_sub:
        partes.append("</ul>")
    return "".join(partes)


def construir_html(mod, lab, titulo, datos, consigna, solucion) -> str:
    fichas = "\n".join(
        f"<tr><th>{html.escape(k)}</th><td><code>{html.escape(v)}</code></td></tr>"
        for k, v in datos.items()
    ) or "<tr><td>(sin datos de escenario)</td></tr>"

    pasos = formatear_consigna(consigna) or "<li>(sin consigna)</li>"

    # La primera sección del .md es "Generar el escenario": ya está cubierta
    # por la sección Escenario, así que se omite para no repetir.
    secciones = [(t, c) for t, c in solucion
                 if "Generar el escenario" not in t]

    sol_html = []
    for t, c in secciones:
        sol_html.append(f"<h3>{html.escape(t)}</h3>")
        sol_html.append(md_a_html(c))

    return f"""<!doctype html>
<html lang="es"><head><meta charset="utf-8"><style>{CSS}</style></head><body>
<div class="cab">
  <div class="mod">Módulo {html.escape(mod)} · {html.escape(TITULOS_MODULO.get(mod, ""))}</div>
  <h1>{html.escape(titulo or lab)}</h1>
  <div class="sub">Desafío · <code>{html.escape(lab)}</code></div>
</div>

<h2>Objetivo</h2>
<p>Resolver el ejercicio <strong>{html.escape(titulo or lab)}</strong> del
módulo {html.escape(mod)}. El script generador deja el escenario armado; la
tarea es completar la consigna y verificar el resultado.</p>

<h2>Escenario</h2>
<table>{fichas}</table>

<h2>Consigna</h2>
<ul class="pasos">{pasos}</ul>

<div class="nota">
<strong>Cómo se hace:</strong> generá el escenario con el script del ejercicio y
seguí los pasos de la solución. Cada bloque de comandos se puede copiar tal cual.
Al final, el <code>answers.sh</code> del mismo lab verifica automáticamente todos
los puntos y devuelve <code>0</code> sólo si todo está bien.
</div>

<h2 class="salto">Solución paso a paso</h2>
{"".join(sol_html)}

<footer>devops-taskflow · módulo {html.escape(mod)} · {html.escape(lab)}</footer>
</body></html>
"""


def main() -> int:
    if len(sys.argv) < 4:
        print("uso: gen-desafio.py <modulo> <lab> <salida.pdf>", file=sys.stderr)
        return 2
    mod, lab, salida = sys.argv[1], sys.argv[2], Path(sys.argv[3])

    script = Path(mod) / "scripts" / f"{lab}.sh"
    sol_md = Path(mod) / "soluciones" / f"{lab}.md"
    if not script.is_file():
        print(f"ERROR: no existe {script}", file=sys.stderr)
        return 1

    texto = script.read_text(encoding="utf-8")
    vars_ = extraer_variables(texto)
    consigna = [(s, expandir(t, vars_)) for s, t in extraer_consigna(texto)]
    titulo = extraer_titulo(texto)
    datos = extraer_escenario(texto)

    # Los scripts de setup (00_*) no tienen guía de solución: no son ejercicios.
    if sol_md.is_file():
        solucion = extraer_solucion(sol_md.read_text(encoding="utf-8"))
    else:
        solucion = []

    html_txt = construir_html(mod, lab, titulo, datos, consigna, solucion)
    salida.parent.mkdir(parents=True, exist_ok=True)
    tmp = salida.with_suffix(".html")
    tmp.write_text(html_txt, encoding="utf-8")

    cmd = [
        "google-chrome", "--headless", "--disable-gpu", "--no-sandbox",
        "--no-pdf-header-footer", f"--print-to-pdf={salida.resolve()}",
        tmp.resolve().as_uri(),
    ]
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
    tmp.unlink(missing_ok=True)
    if not salida.is_file():
        print(f"ERROR generando PDF: {r.stderr[:400]}", file=sys.stderr)
        return 1
    print(f"  {salida} ({salida.stat().st_size // 1024} KB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
