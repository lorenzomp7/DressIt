/**
 * Read-only mode of the Render standby (READ_ONLY=1, deploy/render): it serves the last backup of the VM,
 * so every change answers 503 and the app can tell the user. Logging in stays possible, because reading
 * one's wardrobe needs a token; on the database side the role is read-only as well (deploy/render/avvio.sh).
 */
export const READ_ONLY_MESSAGE =
  "Server di riserva in sola lettura: vedi i dati dell'ultimo backup, le modifiche tornano quando il server principale risponde.";

const READ_METHODS = new Set(["GET", "HEAD", "OPTIONS"]);
/** POST routes that only read: logging in to see one's data. */
const ALLOWED_WRITES = new Set(["POST /auth/login"]);

/** True when a request would change data and must be refused in read-only mode. */
export function blockedInReadOnly(method: string, url: string): boolean {
  const m = method.toUpperCase();
  if (READ_METHODS.has(m)) return false;
  const path = (url.split("?")[0] ?? "").replace(/\/+$/, "") || "/";
  return !ALLOWED_WRITES.has(`${m} ${path}`);
}
