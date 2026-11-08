import { createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT } from "npm:jose@6.1.0";

const appleKeys = createRemoteJWKSet(new URL("https://appleid.apple.com/auth/keys"));
const reply = (status: number, code: string) => Response.json({ code }, { status, headers: { "Cache-Control": "no-store" } });
const timeout = () => AbortSignal.timeout(12_000);

export async function deleteAccount(request: Request, send: typeof fetch = fetch) {
  if (request.method !== "POST") return reply(405, "method_not_allowed");
  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply(401, "authentication_required");
  if (Number(request.headers.get("Content-Length") ?? 0) > 8192) return reply(413, "invalid_request");
  try {
    const raw = await request.text();
    if (raw.length > 8192) return reply(413, "invalid_request");
    const input = JSON.parse(raw);
    if (!input || typeof input !== "object" || Array.isArray(input)) return reply(400, "invalid_request");
    const fields = Object.keys(input).sort().join(",");
    const appleProof = fields === "authorization_code,nonce" &&
      typeof input.authorization_code === "string" && input.authorization_code.length <= 4096 && !!input.authorization_code &&
      typeof input.nonce === "string" && input.nonce.length >= 16 && input.nonce.length <= 256;
    if (fields !== "" && !appleProof) return reply(400, "invalid_request");
    const base = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    // Verify the caller with Auth. Never accept a user ID from the request body.
    const userResponse = await send(`${base}/auth/v1/user`, {
      headers: { apikey: serviceKey, Authorization: authorization }, signal: timeout(),
    });
    if (!userResponse.ok) return reply(401, "authentication_required");
    const user = await userResponse.json();
    const appleIdentity = user.identities?.find((identity: { provider: string }) => identity.provider === "apple");
    if (typeof user.id !== "string") return reply(401, "authentication_required");
    // Auth's verified identities, never a client-selected provider, decide whether
    // Apple revocation is required. A password identity cannot bypass it.
    if (appleIdentity) {
      const subject = appleIdentity.identity_data?.sub;
      if (typeof subject !== "string" || !appleProof) return reply(400, "apple_reauthentication_required");
      const clientID = Deno.env.get("APPLE_CLIENT_ID");
      const teamID = Deno.env.get("APPLE_TEAM_ID");
      const keyID = Deno.env.get("APPLE_KEY_ID");
      const privateKey = Deno.env.get("APPLE_PRIVATE_KEY");
      if (!clientID || !teamID || !keyID || !privateKey) return reply(503, "deletion_unavailable");
      const key = await importPKCS8(privateKey.replaceAll("\\n", "\n"), "ES256");
      const secret = await new SignJWT({}).setProtectedHeader({ alg: "ES256", kid: keyID })
        .setIssuer(teamID).setSubject(clientID).setAudience("https://appleid.apple.com")
        .setIssuedAt().setExpirationTime("5m").sign(key);
      const tokensResponse = await send("https://appleid.apple.com/auth/token", {
        method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, signal: timeout(),
        body: new URLSearchParams({ client_id: clientID, client_secret: secret,
          code: input.authorization_code, grant_type: "authorization_code" }),
      });
      if (!tokensResponse.ok) return reply(400, "apple_reauthentication_required");
      const tokens = await tokensResponse.json();
      const { payload } = await jwtVerify(tokens.id_token, appleKeys, {
        issuer: "https://appleid.apple.com", audience: clientID, algorithms: ["RS256"], maxTokenAge: "5m", clockTolerance: 10,
      });
      const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(input.nonce));
      const expectedNonce = Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
      if (payload.sub !== subject || payload.nonce !== expectedNonce) return reply(403, "apple_account_mismatch");
      const token = tokens.refresh_token ?? tokens.access_token;
      if (typeof token !== "string" || !token) return reply(502, "apple_revocation_failed");
      const revoked = await send("https://appleid.apple.com/auth/revoke", {
        method: "POST", headers: { "Content-Type": "application/x-www-form-urlencoded" }, signal: timeout(),
        body: new URLSearchParams({ client_id: clientID, client_secret: secret, token,
          token_type_hint: tokens.refresh_token ? "refresh_token" : "access_token" }),
      });
      if (!revoked.ok) return reply(502, "apple_revocation_failed");
    } else {
      const identity = user.identities?.find((identity: { provider: string }) =>
        identity.provider === "email");
      if (typeof identity?.identity_data?.sub !== "string") return reply(403, "identity_required");
      if (fields !== "") return reply(400, "invalid_request");
    }
    // The auth.users trigger removes app data atomically with the Auth account.
    const deleted = await send(`${base}/auth/v1/admin/users/${encodeURIComponent(user.id)}`, {
      method: "DELETE", headers: { apikey: serviceKey, Authorization: `Bearer ${serviceKey}` }, signal: timeout(),
    });
    if (!deleted.ok) return reply(503, "deletion_retry_required");
    return reply(200, "deleted");
  } catch {
    // Never log authorization codes, tokens, keys or upstream response bodies.
    return reply(503, "deletion_retry_required");
  }
}
