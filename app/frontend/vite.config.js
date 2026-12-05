import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';

// El proxy sólo se usa en desarrollo local (`npm run dev`): en el contenedor
// el frontend es estático y nginx hace el proxy /api/ al backend.
export default defineConfig({
  plugins: [react()],
  server: {
    port: 5173,
    proxy: {
      '/api': {
        target: 'http://localhost:8000',
        changeOrigin: true,
      },
    },
  },
  build: {
    outDir: 'dist',
    sourcemap: false,
  },
});
