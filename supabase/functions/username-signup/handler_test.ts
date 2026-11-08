import { usernameSignup } from "./handler.ts";

Deno.env.set("SUPABASE_URL", "https://auth.example.invalid");
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "test-service-key");
const password = "test-password";
function assert(value: unknown, message: string) { if (!value) throw new Error(message); }
function request(body: unknown) {
  return new Request("https://edge.example.invalid/username-signup", { method: "POST", body: JSON.stringify(body) });
}
function upstream(allowed = true, errorCode?: string) {
  const calls: { url: string; body: Record<string, unknown> }[] = [];
  const send: typeof fetch = async (url, options) => {
    const target = String(url);
    calls.push({ url: target, body: JSON.parse(String(options?.body)) });
    if (target.endsWith("/rpc/claim_username_signup")) return Response.json(allowed);
    assert(target === "https://auth.example.invalid/auth/v1/admin/users", "Unexpected admin route");
    return errorCode ? Response.json({ code: 422, error_code: errorCode, msg: "private upstream detail" }, { status: 422 }) : Response.json({ id: "new-user" });
  };
  return { send, calls };
}

Deno.test("Username signup creates only a reserved identity after claiming the budget", async () => {
  const stub = upstream();
  const response = await usernameSignup(request({ username: "test_user", password }), stub.send);
  assert(response.status === 201 && stub.calls.length === 2, "Signup failed");
  const body = stub.calls[1].body;
  assert(body.email === "test_user@accounts.moyeoba.invalid" && body.email_confirm === true, "Wrong identity namespace");
  assert(body.password === password && Object.keys(body).sort().join(",") === "email,email_confirm,password", "Unexpected credential or privilege fields");
  assert((await response.text()) === '{"code":"created"}', "Credentials exposed in response");
});

Deno.test("Invalid usernames, weak passwords and injected privileges do not reach Auth", async () => {
  const bodies = [
    { username: "victim@example.com", password }, { username: "MixedCase", password },
    { username: "username\n", password }, { username: "abc", password },
    { username: "test_user", password: "short" }, { username: "test_user", password: "가".repeat(25) },
    { username: "test_user", password, role: "service_role" },
    { username: "test_user", password, app_metadata: { admin: true } }, [],
  ];
  for (const body of bodies) {
    const stub = upstream();
    assert((await usernameSignup(request(body), stub.send)).status === 400, "Invalid input accepted");
    assert(stub.calls.length === 0, "Invalid input reached server admin");
  }
});

Deno.test("Exhausted signup budget cannot create another account", async () => {
  const stub = upstream(false);
  assert((await usernameSignup(request({ username: "test_user", password }), stub.send)).status === 429, "Budget bypassed");
  assert(stub.calls.length === 1, "Budget failure reached admin creation");
});

Deno.test("Taken usernames are recoverable and unknown Auth errors stay private", async () => {
  for (const [code, status, expected] of [["email_exists", 409, "username_taken"], ["unexpected", 503, "signup_unavailable"]] as const) {
    const stub = upstream(true, code);
    const response = await usernameSignup(request({ username: "test_user", password }), stub.send);
    assert(response.status === status && (await response.json()).code === expected, "Incorrect error disclosure or status");
  }
});
