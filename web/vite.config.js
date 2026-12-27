import { defineConfig } from 'vite';
import vue from '@vitejs/plugin-vue';
import { mockApiPlugin } from './mock/viteMockPlugin.js';

export default defineConfig({
  plugins: [vue(), mockApiPlugin()],
  build: {
    outDir: 'dist',
    emptyOutDir: true,
    sourcemap: false,
  },
});
