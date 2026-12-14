import { deleteAccount } from "../_shared/delete-account.ts";

Deno.serve((req) => deleteAccount(req, false));
