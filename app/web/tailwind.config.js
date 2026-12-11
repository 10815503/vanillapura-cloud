/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{js,jsx}'],
  theme: {
    extend: {
      colors: {
        bean: { 50: '#faf7f2', 100: '#f3ece0', 200: '#e6d8c1', 300: '#d2b993', 500: '#9a6b3c', 600: '#7c5230', 700: '#5e3d25', 800: '#3f2a1b', 900: '#2a1c12' }
      },
      fontFamily: { sans: ['Inter', 'system-ui', 'sans-serif'] }
    }
  },
  plugins: []
}
