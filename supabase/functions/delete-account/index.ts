import { deleteAccount } from "./handler.ts";

Deno.serve((request: Request) => deleteAccount(request));
