import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// `npm run build` writes the finished app into the API's wwwroot folder,
// so the ASP.NET Core API serves the front end and the API from one address.
export default defineConfig({
  plugins: [react()],
  build: { outDir: '../api/wwwroot', emptyOutDir: true },
  server: { proxy: { '/api': 'http://localhost:5080' } }   // for `npm run dev`
})
