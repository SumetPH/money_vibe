// The URL comes exclusively from server configuration. Never forward JWTs
// to a client-supplied URL or follow redirects.
export async function removeNeonProfile(
  endpoint: string,
  jwt: string,
  userId: string,
  send: typeof fetch = fetch,
) {
  if (
    !/^https:\/\/[a-z0-9-]+\.apirest\.[a-z0-9.-]+\.neon\.tech\/(?:[A-Za-z0-9_-]+\/)?rest\/v1$/
      .test(endpoint)
  ) throw new Error("Invalid Neon Data API endpoint");
  const response = await send(endpoint + "/rpc/remove_neon_profile", {
    method: "POST",
    headers: {
      Authorization: "Bearer " + jwt,
      "Content-Type": "application/json",
    },
    body: "{}",
    redirect: "error",
    signal: AbortSignal.timeout(15000),
  });
  if (!response.ok || await response.json() !== userId) {
    throw new Error("Cannot confirm Neon removal");
  }
}
