import cors from "@fastify/cors";
import multipart from "@fastify/multipart";
import rateLimit from "@fastify/rate-limit";
import fastifyStatic from "@fastify/static";
import Fastify from "fastify";
import { mkdirSync } from "node:fs";
import { config } from "./config.js";
import authPlugin from "./plugins/auth.js";
import adminRoutes from "./routes/admin.js";
import authRoutes from "./routes/auth.js";
import healthRoutes from "./routes/health.js";
import itemRoutes from "./routes/items.js";
import lookRoutes from "./routes/looks.js";
import mcpRoutes from "./routes/mcp.js";
import mismatchRuleRoutes from "./routes/mismatchRules.js";
import outfitRoutes from "./routes/outfits.js";
import { ConflictError } from "./repositories/outfits.js";
import { blockedInReadOnly, READ_ONLY_MESSAGE } from "./readOnly.js";
import { localStorage } from "./services/storage.js";

export async function buildApp() {
  const app = Fastify({
    logger: config.isProduction
      ? { level: "info" }
      : config.NODE_ENV === "test"
        ? false
        : { level: "debug", transport: undefined },
    // Caddy terminates TLS in front of the API; trust X-Forwarded-* for client IPs (rate limiting).
    trustProxy: true,
    bodyLimit: 1024 * 1024,
  });

  await app.register(cors, {
    origin: config.corsOrigins,
    methods: ["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
    allowedHeaders: ["Content-Type", "Authorization"],
    maxAge: 86400,
  });
  if (config.READ_ONLY) {
    // after CORS (the browser can read the 503), before rate limiting and authentication: a change never reaches a route
    app.addHook("onRequest", async (request, reply) => {
      if (blockedInReadOnly(request.method, request.url)) {
        return reply.code(503).header("Retry-After", "300").send({ error: READ_ONLY_MESSAGE, readOnly: true });
      }
    });
  }
  await app.register(rateLimit, { max: 120, timeWindow: "1 minute" });
  await app.register(multipart, { limits: { fileSize: 10 * 1024 * 1024, files: 1 } });
  await app.register(authPlugin);

  if (!config.useCloudinary) {
    mkdirSync(localStorage.root, { recursive: true });
    await app.register(fastifyStatic, {
      root: localStorage.root,
      prefix: "/uploads/",
      maxAge: "7d",
      immutable: true,
    });
  }

  app.setErrorHandler((err, request, reply) => {
    const status = (err as { statusCode?: number }).statusCode ?? 500;
    if (status >= 500) request.log.error({ err }, "unhandled error");
    if (err instanceof ConflictError) {
      request.log.warn({ err: err.cause, code: err.code, constraint: err.constraint, detail: err.detail }, "concurrent change: 409");
    }
    reply.code(status).send({
      error: status >= 500 ? "Errore interno del server" : (err as Error).message,
    });
  });

  await app.register(healthRoutes);
  await app.register(authRoutes);
  await app.register(itemRoutes);
  await app.register(outfitRoutes);
  await app.register(mismatchRuleRoutes);
  await app.register(lookRoutes);
  await app.register(adminRoutes);
  await app.register(mcpRoutes);

  return app;
}
