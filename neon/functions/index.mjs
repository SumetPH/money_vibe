import { createRemoteJWKSet, jwtVerify } from "jose";
import { FetchHttpHandler } from "@smithy/fetch-http-handler";
import {
  S3Client, GetObjectCommand, PutObjectCommand, DeleteObjectCommand,
  ListObjectsV2Command, DeleteObjectsCommand,
} from "@aws-sdk/client-s3";

const maxBytes = 2 * 1024 * 1024;
const buckets = ["account-icons", "stock-logos"];
const imagePath = /^(account-icons|stock-logos)\/[0-9a-f-]{36}\/[0-9a-f-]{36}$/;
const json = (data, status = 200) => Response.json(data, {status});
let keys;
async function subject(token) {
  keys ??= createRemoteJWKSet(new URL(process.env.NEON_AUTH_JWKS_URL));
  return verifiedSubject(token, keys, process.env.NEON_AUTH_BASE_URL);
}

export async function verifiedSubject(token, keySet, authBaseUrl) {
  // Managed Better Auth uses the branch origin, excluding /<database>/auth.
  const {payload} = await jwtVerify(token, keySet, {
    issuer: new URL(authBaseUrl).origin,
    requiredClaims: ["exp", "sub"],
  });
  if (!/^[0-9a-f-]{36}$/.test(payload.sub)) throw new Error("Missing user");
  return payload.sub;
}

function imageType(bytes) {
  if (bytes.subarray(0, 8).toString("hex") === "89504e470d0a1a0a") return "image/png";
  if (bytes.subarray(0, 3).toString("hex") === "ffd8ff") return "image/jpeg";
  if (bytes.toString("ascii", 0, 4) === "RIFF" && bytes.toString("ascii", 8, 12) === "WEBP") return "image/webp";
}

async function limited(stream, limit) {
  const chunks = [];
  let size = 0;
  for await (const chunk of stream) {
    size += chunk.length;
    if (size > limit) throw new Error("Too large");
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}

// Use the runtime's fetch transport and bound each storage call below the app timeout.
export function createStorage(env = process.env, customFetch = fetch) {
  const client = new S3Client({
    forcePathStyle: true,
    endpoint: env.AWS_ENDPOINT_URL_S3,
    region: env.AWS_REGION,
    credentials: async () => {
      if (!env.AWS_ENDPOINT_URL_S3 || !env.AWS_ACCESS_KEY_ID || !env.AWS_SECRET_ACCESS_KEY) {
        throw new Error("Missing storage configuration");
      }
      return {accessKeyId:env.AWS_ACCESS_KEY_ID,secretAccessKey:env.AWS_SECRET_ACCESS_KEY,
        sessionToken:env.AWS_SESSION_TOKEN};
    },
    expectContinueHeader: false,
    maxAttempts: 1,
    requestHandler: new FetchHttpHandler({
      customFetch, requestInit: () => ({redirect:"error"}),
    }),
  });
  return {async send(command) {
    try {
      return await client.send(command, {abortSignal:AbortSignal.timeout(9000)});
    } catch (error) {
      console.error("storage",command.constructor.name,error.name,error.$metadata?.httpStatusCode);
      throw error;
    }
  }};
}

export function createHandler({verify = subject, storage = createStorage(),
  bucket = process.env.MV_BUCKET, download = fetch} = {}) {
  async function route(req) {
    const url = new URL(req.url);
    const path = url.pathname;
    if (req.method === "OPTIONS") return new Response(null,{status:204});
    if (req.method === "GET" && path.startsWith("/image/")) {
      const Key = path.slice(7);
      if (!imagePath.test(Key)) return json({},404);
      const object = await storage.send(new GetObjectCommand({Bucket:bucket,Key}));
      return new Response(object.Body.transformToWebStream(), {headers:{
        "Content-Type":object.ContentType, "X-Content-Type-Options":"nosniff",
        "Cache-Control":"public,max-age=300",
      }});
    }
    if (req.method !== "POST") return json({},405);
    const bearer = req.headers.get("Authorization");
    if (!bearer?.startsWith("Bearer ")) return json({},401);
    let uid;
    try { uid = await verify(bearer.slice(7)); } catch (error) {
      if (verify === subject) {
        console.log("Auth verification failed", error.code ?? error.name,
          Boolean(process.env.NEON_AUTH_BASE_URL), Boolean(process.env.NEON_AUTH_JWKS_URL));
      }
      return json({},401);
    }
    const body = JSON.parse((await limited(req.body, 3 * 1024 * 1024)).toString());
    if (path === "/yahoo-quote") {
      if (typeof body.ticker !== "string" || !/^[A-Za-z0-9.^=-]{1,20}$/.test(body.ticker)) return json({},400);
      const quote = await download("https://query1.finance.yahoo.com/v8/finance/chart/" +
        encodeURIComponent(body.ticker) + "?interval=1d&range=1d", {
          headers:{"User-Agent":"Mozilla/5.0"},signal:AbortSignal.timeout(8000),redirect:"error",
        });
      if (!quote.ok) return json({},502);
      const meta = (await quote.json()).chart?.result?.[0]?.meta;
      return meta ? json({meta}) : json({},404);
    }
    if (!bucket) return json({},503);
    if (path === "/remove") {
      if (!imagePath.test(body.key) || body.key.split("/")[1] !== uid) return json({},403);
      await storage.send(new DeleteObjectCommand({Bucket:bucket,Key:body.key}));
      return json({ok:true});
    }
    if (path === "/purge") {
      for (const category of buckets) {
        for (;;) {
          const list = await storage.send(new ListObjectsV2Command({Bucket:bucket,Prefix:category+"/"+uid+"/"}));
          if (!list.Contents?.length) break;
          const result = await storage.send(new DeleteObjectsCommand({Bucket:bucket,
            Delete:{Objects:list.Contents.map(({Key})=>({Key}))}}));
          if (result.Errors?.length) return json({},502);
          if (!list.IsTruncated) break;
        }
      }
      return json({ok:true});
    }
    let bytes;
    let category;
    if (path === "/mirror") {
      const src = new URL(body.sourceUrl);
      if (src.protocol !== "https:" || !/(^|\.)finnhub\.io$/.test(src.hostname) ||
          src.port || src.username || src.password) return json({},400);
      const image = await download(src,{signal:AbortSignal.timeout(8000),redirect:"error"});
      if (!image.ok) return json({},502);
      bytes = await limited(image.body,maxBytes);
      category = "stock-logos";
    } else if (path === "/upload" && buckets.includes(body.bucket) && typeof body.bytes === "string") {
      bytes = Buffer.from(body.bytes,"base64");
      category = body.bucket;
    } else return json({},400);
    const ContentType = imageType(bytes);
    if (!ContentType || bytes.length > maxBytes) return json({},400);
    const Key = category+"/"+uid+"/"+crypto.randomUUID();
    await storage.send(new PutObjectCommand({Bucket:bucket,Key,Body:bytes,ContentType}));
    return json({publicUrl:url.origin+"/image/"+Key});
  }
  return {async fetch(req) {
    let result;
    try { result = await route(req); } catch (error) {
      const missingImage = req.method === "GET" &&
        (error.name === "NoSuchKey" || error.$metadata?.httpStatusCode === 404);
      result = json({},missingImage ? 404 : 502);
    }
    result.headers.set("Access-Control-Allow-Origin","*");
    result.headers.set("Access-Control-Allow-Headers","authorization,content-type");
    result.headers.set("Access-Control-Allow-Methods","GET,POST,OPTIONS");
    return result;
  }};
}
export default createHandler();
