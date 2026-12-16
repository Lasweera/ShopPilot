/// <reference types="vitest/config" />
import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';

// The backend serves the built files at /admin-panel/. While developing, `npm run dev` proxies the API to it.
export default defineConfig({
  base: '/admin-panel/',
  plugins: [react()],
  server: { port: 5173, proxy: { '/api': 'http://localhost:3000' } },
  build: { outDir: 'dist', sourcemap: false },
  test: { environment: 'jsdom', globals: true, setupFiles: './src/test/setup.ts', css: false },
});
