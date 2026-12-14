import { removeNeonProfile } from "../../supabase/functions/_shared/neon-profile.ts";

const url =
  "https://ep-test.apirest.ap-southeast-1.aws.neon.tech/neondb/rest/v1";
Deno.test("purge only the signed-in profile via a fixed RPC", async () => {
  let sent = false;
  await removeNeonProfile(url, "sample", "a", async (endpoint, init) => {
    if (
      endpoint !== url + "/rpc/remove_neon_profile" ||
      init?.redirect !== "error" || init?.body !== "{}" ||
      new Headers(init.headers).get("authorization") !== "Bearer sample"
    ) {
      throw new Error("Invalid RPC");
    }
    sent = true;
    return Response.json("a");
  });
  if (!sent) throw new Error("No call");
});
Deno.test("reject a failed or mismatched deletion", async () => {
  for (
    const result of [Response.json("b"), new Response("", { status: 503 })]
  ) {
    try {
      await removeNeonProfile(url, "sample", "a", async () => result);
    } catch {
      continue;
    }
    throw new Error("Expected failure");
  }
});
