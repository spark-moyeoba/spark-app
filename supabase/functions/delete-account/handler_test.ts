import { deleteAccount } from "./handler.ts";

// Stub only Auth/provider HTTP. This exercises the real deletion handler's
// trust boundary; DB trigger cleanup is covered by tests/account_deletion.py.
const accountID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1";
Deno.env.set("SUPABASE_URL", "https://auth.example.invalid");
Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "test-service-key");

function assert(value: unknown, message: string) {
  if (!value) throw new Error(message);
}

function request(body: unknown = {}, authenticated = true) {
  return new Request("https://edge.example.invalid/delete-account", {
    method: "POST", body: JSON.stringify(body),
    headers: authenticated ? { Authorization: "Bearer test-user-token" } : {},
  });
}

function auth(providers: string[], authStatus = 200, deleteStatus = 200) {
  const calls: { url: string; method: string }[] = [];
  const send: typeof fetch = async (url, options) => {
    const target = String(url);
    calls.push({ url: target, method: options?.method ?? "GET" });
    if (target.endsWith("/auth/v1/user")) {
      assert(new Headers(options?.headers).get("Authorization") === "Bearer test-user-token", "Must verify caller token");
      return Response.json({ id: accountID, identities: providers.map(provider => ({ provider, identity_data: { sub: `${provider}-subject` } })) }, { status: authStatus });
    }
    assert(target === `https://auth.example.invalid/auth/v1/admin/users/${accountID}`, "Only verified caller may be deleted");
    assert(options?.method === "DELETE", "Expected hard deletion");
    return Response.json({}, { status: deleteStatus });
  };
  return { send, calls };
}

for (const provider of ["email"]) Deno.test(`${provider} account deletes the verified caller without requiring Apple`, async () => {
  const stub = auth([provider]);
  const response = await deleteAccount(request(), stub.send);
  assert(response.status === 200, "Password-account deletion failed");
  assert(stub.calls.length === 2 && stub.calls[1].method === "DELETE", "Missing verified deletion");
});

for (const providers of [["apple"], ["email", "apple"]]) {
  Deno.test(`${providers.join("+")} cannot skip Apple revocation with an empty request`, async () => {
    const stub = auth(providers);
    const response = await deleteAccount(request(), stub.send);
    assert(response.status === 400, "Apple proof bypass accepted");
    assert((await response.json()).code === "apple_reauthentication_required", "Wrong recovery instruction");
    assert(stub.calls.length === 1, "Deletion attempted before Apple revocation");
  });
}

Deno.test("Client cannot select another account or override its provider", async () => {
  for (const body of [{ user_id: "victim" }, { provider: "email" }, []]) {
    const stub = auth(["apple"]);
    const response = await deleteAccount(request(body), stub.send);
    assert(response.status === 400 && stub.calls.length === 0, "Untrusted fields accepted");
  }
});

Deno.test("Missing and rejected sessions never reach admin deletion", async () => {
  const missing = auth(["email"]);
  assert((await deleteAccount(request({}, false), missing.send)).status === 401, "Missing auth accepted");
  assert(missing.calls.length === 0, "Missing auth performed work");
  const rejected = auth(["email"], 401);
  assert((await deleteAccount(request(), rejected.send)).status === 401, "Invalid auth accepted");
  assert(rejected.calls.length === 1, "Invalid auth reached deletion");
});

Deno.test("Unknown identity and incomplete server deletion are not successes", async () => {
  const unknown = auth(["unknown"]);
  assert((await deleteAccount(request(), unknown.send)).status === 403, "Unknown identity accepted");
  assert(unknown.calls.length === 1, "Unknown identity deleted");
  const failed = auth(["email"], 200, 503);
  const response = await deleteAccount(request(), failed.send);
  assert(response.status === 503 && (await response.json()).code === "deletion_retry_required", "Failure reported as success");
});
