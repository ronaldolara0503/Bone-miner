/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{js,ts,jsx,tsx}'],
  theme: {
    extend: {
      colors: {
        ink: {
          900: '#0a0a0a',
          800: '#121212',
          700: '#1a1a1a',
          600: '#222222',
          500: '#2c2c2c',
          400: '#3a3a3a',
        },
        gold: {
          50: '#fbf6e3',
          100: '#f5e9c0',
          200: '#ecd98c',
          300: '#e0c455',
          400: '#d4af37',
          500: '#c39a2b',
          600: '#a07d1f',
          700: '#7a6018',
          800: '#544311',
          900: '#3a2e0c',
        },
      },
      boxShadow: {
        gold: '0 0 20px -4px rgba(212,175,55,0.45)',
        'gold-lg': '0 0 40px -8px rgba(212,175,55,0.6)',
        card: '0 8px 24px -12px rgba(0,0,0,0.8)',
      },
    },
  },
  plugins: [],
};
