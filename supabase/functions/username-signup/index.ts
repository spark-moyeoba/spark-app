import { usernameSignup } from "./handler.ts";

Deno.serve((request: Request) => usernameSignup(request));
