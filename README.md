# OB Motors

Premium vehicle inventory and dealership management portal for OB Motors in Accra, Ghana.

## Tech Stack

- **Framework**: [TanStack Start](https://tanstack.com/start) + [React 19](https://react.dev)
- **Bundler**: [Vite 8](https://vitejs.dev)
- **Styling**: [Tailwind CSS v4](https://tailwindcss.com) + Radix UI primitives
- **Database & Auth**: [Supabase](https://supabase.com) (PostgreSQL, Row-Level Security, Auth, Storage)
- **State & Caching**: [TanStack Query](https://tanstack.com/query)

## Quick Start (Local Development)

### 1. Prerequisites
- **Node.js** (v20+ recommended) or **Bun**

### 2. Environment Configuration
Configure your local `.env` file with your Supabase credentials (`SUPABASE_PROJECT_ID`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_URL`, and their `VITE_` counterparts).

### 3. Install Dependencies
```bash
npm install
# or: bun install
```

### 4. Start Development Server
```bash
npm run dev
# or: bun run dev
```

The application will be accessible at `http://localhost:3000` (or `http://localhost:5173`).

### 5. Production Build
```bash
npm run build
npm run preview
```
