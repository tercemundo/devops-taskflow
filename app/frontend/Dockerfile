# ============================================================================
# frontend — build de Vite + nginx para servir estáticos
# Stage 1: compila la SPA con Node.
# Stage 2: nginx alpine con sólo los estáticos y la config del proxy.
# ============================================================================
FROM node:20-alpine AS builder

WORKDIR /app

# Copiar primero los manifiestos para aprovechar la caché de capas: si no
# cambian las dependencias, `npm ci` no se vuelve a ejecutar.
COPY package.json package-lock.json* ./
RUN if [ -f package-lock.json ]; then npm ci; else npm install; fi

COPY . .
RUN npm run build

# ---------------------------------------------------------------------------
FROM nginx:1.27-alpine AS runtime

# Config propia: sirve la SPA y hace proxy de /api/ al backend.
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=builder /app/dist /usr/share/nginx/html

EXPOSE 8080

HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8080/ >/dev/null 2>&1 || exit 1

CMD ["nginx", "-g", "daemon off;"]
