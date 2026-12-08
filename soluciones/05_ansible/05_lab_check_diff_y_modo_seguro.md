# Solución — `05_lab_check_diff_y_modo_seguro.sh`

**Script generador:** `scripts/05_ansible/05_lab_check_diff_y_modo_seguro.sh`
**Escenario creado en:** `/tmp/lab-ansible-check`
**Respuesta ejecutable:** `soluciones/05_ansible/05_lab_check_diff_y_modo_seguro.answers.sh`
**Tema:** `--syntax-check`, `ansible-lint`, `--check`, `--diff` e idempotencia.

---

## 1. Validación estática

```bash
ansible-playbook --syntax-check site.yml   # sólo parsea: no ejecuta nada
ansible-lint site.yml                      # buenas prácticas (FQCN, permisos, yaml)
```

`.ansible-lint` del proyecto permite omitir reglas puntuales con justificación:

```yaml
skip_list:
  - yaml[line-length]
```

## 2. `--check`: simular sin tocar nada

```bash
ansible-playbook -i inventory.yml site.yml           # aplica (crea app.conf y datos/)
ansible-playbook -i inventory.yml site.yml --check   # changed=0: no hay deriva
```

## 3. `--check --diff`: ver el cambio antes de aplicarlo

```bash
sed -i 's/MAX_WORKERS=4/MAX_WORKERS=99/' app.conf    # deriva manual
ansible-playbook -i inventory.yml site.yml --check --diff
# -MAX_WORKERS=99
# +MAX_WORKERS=4
grep MAX_WORKERS app.conf     # sigue 99: --check NO aplica
ansible-playbook -i inventory.yml site.yml           # ahora sí: vuelve a 4
```

> **Clave:** `--check` predice qué tareas cambiarían; `--diff` muestra el diff del
> contenido. Ninguno modifica el sistema.

## 4. Flujo recomendado para producción

```
syntax-check → ansible-lint → --check --diff → apply → 2ª pasada con changed=0
```

La **idempotencia** es la prueba final: la segunda corrida no debe cambiar nada.

## 5. Verificación automática

```bash
bash soluciones/05_ansible/05_lab_check_diff_y_modo_seguro.answers.sh
```

## 6. Limpieza

```bash
bash cleanup/05_ansible/05_lab_check_diff_y_modo_seguro.cleanup.sh
```
