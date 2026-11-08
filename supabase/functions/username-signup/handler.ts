const reply = (status: number, code: string) => Response.json({ code }, { status, headers: { "Cache-Control": "no-store" } });

export async function usernameSignup(request: Request, send: typeof fetch = fetch) {
  if (request.method !== "POST") return reply(405, "method_not_allowed");
  if (Number(request.headers.get("Content-Length") ?? 0) > 4096) return reply(413, "invalid_request");
  try {
    const raw = await request.text();
    if (raw.length > 4096) return reply(413, "invalid_request");
    let input;
    try { input = JSON.parse(raw); } catch { return reply(400, "invalid_request"); }
    if (!input || typeof input !== "object" || Array.isArray(input) ||
      Object.keys(input).sort().join(",") !== "password,username") return reply(400, "invalid_request");
    if (typeof input.username !== "string" || input.username !== input.username.trim() ||
      !/^[a-z0-9_]{4,24}$/.test(input.username)) return reply(400, "invalid_username");
    if (typeof input.password !== "string" || [...input.password].length < 8 ||
      new TextEncoder().encode(input.password).length > 72) return reply(400, "invalid_password");

    const base = Deno.env.get("SUPABASE_URL")!;
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const headers = { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" };
    const budget = await send(`${base}/rest/v1/rpc/claim_username_signup`, {
      method: "POST", headers: { ...headers, "Content-Profile": "api", "Accept-Profile": "api" },
      body: "{}", signal: AbortSignal.timeout(12_000),
    });
    if (!budget.ok) return reply(503, "signup_unavailable");
    if (await budget.json() !== true) return reply(429, "signup_rate_limited");

    // Never accept a real email, arbitrary user ID, role or metadata from the
    // caller. Reserved identities cannot collide with verified Apple addresses.
    const created = await send(`${base}/auth/v1/admin/users`, {
      method: "POST", headers, signal: AbortSignal.timeout(12_000),
      body: JSON.stringify({ email: `${input.username}@accounts.moyeoba.invalid`,
        password: input.password, email_confirm: true }),
    });
    if (!created.ok) {
      const failure = await created.json();
      const code = failure.error_code ?? failure.code;
      if (code === "email_exists" || code === "user_already_exists") return reply(409, "username_taken");
      return reply(503, "signup_unavailable");
    }
    return reply(201, "created");
  } catch {
    // No password, token or upstream response body is logged or returned.
    return reply(503, "signup_unavailable");
  }
}
