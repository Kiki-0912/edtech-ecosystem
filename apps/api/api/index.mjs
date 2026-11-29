// Vercel Function serving the whole Fastify API (vercel.json rewrites every
// path here). It reuses the esbuild bundle built for Netlify
// (`npm run build:netlify`, source: src/netlify-handler.ts), a web-standard
// Request → Response handler. A bundle is needed because the source uses
// extensionless ESM imports and the TypeScript-only @edtech/shared package.
import handler from "../netlify/build/netlify-handler.mjs";

export const GET = handler;
export const HEAD = handler;
export const POST = handler;
export const PUT = handler;
export const PATCH = handler;
export const DELETE = handler;
export const OPTIONS = handler;
