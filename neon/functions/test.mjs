import {test} from "node:test";
import assert from "node:assert/strict";
import {generateKeyPair, SignJWT} from "jose";
import {createHandler,createStorage,verifiedSubject} from "./index.mjs";

const uid=crypto.randomUUID();
const other=crypto.randomUUID();
test("Neon tokens use the branch origin and reject other issuers or signatures",async()=>{
  const origin="https://ep-trial.neonauth.region.aws.neon.tech";
  const base=origin+"/neondb/auth";
  const {privateKey,publicKey}=await generateKeyPair("EdDSA");
  const issue=(issuer)=>new SignJWT({}).setProtectedHeader({alg:"EdDSA"})
    .setSubject(uid).setIssuer(issuer).setExpirationTime("1m").sign(privateKey);
  const token=await issue(origin);
  assert.equal(await verifiedSubject(token,publicKey,base),uid);
  await assert.rejects(verifiedSubject(await issue("https://ep-other.neonauth.region.aws.neon.tech"),publicKey,base),{code:"ERR_JWT_CLAIM_VALIDATION_FAILED"});
  await assert.rejects(verifiedSubject(token,(await generateKeyPair("EdDSA")).publicKey,base),{code:"ERR_JWS_SIGNATURE_VERIFICATION_FAILED"});
});
const send=(handler,path,body,token="valid")=>handler.fetch(new Request("https://trial.example/"+path,{
  method:"POST",body:JSON.stringify(body),headers:{Authorization:"Bearer "+token}
}));
const verify=async token=>{if(token!=="valid") throw new Error(); return uid;};
test("missing images preserve storage 404 without exposing storage errors",async()=>{
  const storage={send:async()=>{throw Object.assign(new Error("private"),{$metadata:{httpStatusCode:404}});}};
  const handler=createHandler({verify,storage,bucket:"test"});
  const result=await handler.fetch(new Request("https://trial.example/image/account-icons/"+uid+"/"+crypto.randomUUID()));
  assert.equal(result.status,404);
  assert.deepEqual(await result.json(),{});
});
test("restricts operations to the current user and approved sources",async()=>{
  let calls=0;
  const handler=createHandler({verify,bucket:"test",storage:{send:async()=>calls++},download:async()=>calls++});
  assert.equal((await send(handler,"purge",{},"expired")).status,401);
  assert.equal((await send(handler,"remove",{key:"stock-logos/"+other+"/"+crypto.randomUUID()})).status,403);
  assert.equal((await send(handler,"mirror",{sourceUrl:"https://example.org/logo"})).status,400);
  assert.equal((await send(handler,"upload",{bucket:"account-icons",bytes:"c3Zn"})).status,400);
  assert.equal(calls,0);
});
test("stores raster images under the signed-in UUID",async()=>{
  let key;
  const handler=createHandler({verify,bucket:"test",storage:{send:async cmd=>{key=cmd.input.Key;}}});
  const result=await send(handler,"upload",{bucket:"account-icons",bytes:"iVBORw0KGgo=",user:other});
  assert.equal(result.status,200);
  assert.equal(key.split("/")[1],uid);
  assert.equal((await result.json()).publicUrl,"https://trial.example/image/"+key);
});
test("returns quote metadata for a ticker",async()=>{
  const handler=createHandler({verify,download:async()=>Response.json({chart:{result:[{meta:{price:5}}]}})});
  assert.deepEqual(await (await send(handler,"yahoo-quote",{ticker:"VOO"})).json(),{meta:{price:5}});
});

test("signed storage requests use fetch at the branch endpoint and round-trip image bytes",async()=>{
  const requests=[];
  let saved;
  const storage=createStorage({
    AWS_ENDPOINT_URL_S3:"https://branch.storage.example",
    AWS_REGION:"ap-southeast-1",
    AWS_ACCESS_KEY_ID:"test",AWS_SECRET_ACCESS_KEY:"fixture",
  },async req=>{
    requests.push(req);
    if(req.method==="PUT"){
      saved=await req.arrayBuffer();
      return new Response(null,{status:200});
    }
    return new Response(saved,{headers:{"Content-Type":"image/png"}});
  });
  const handler=createHandler({verify,storage,bucket:"test"});
  const bytes=Buffer.alloc(2*1024*1024);
  bytes.write("89504e470d0a1a0a",0,"hex");
  const result=await send(handler,"upload",{bucket:"account-icons",bytes:bytes.toString("base64")});
  assert.equal(result.status,200);
  const image=await handler.fetch(new Request((await result.json()).publicUrl));
  assert.equal(image.status,200);
  assert.deepEqual(Buffer.from(await image.arrayBuffer()),bytes);
  assert.deepEqual(requests.map(r=>r.method),["PUT","GET"]);
  for(const req of requests){
    assert.ok(req.url.startsWith("https://branch.storage.example/test/account-icons/"+uid+"/"));
    assert.ok(req.headers.has("authorization"));
    assert.equal(req.headers.has("expect"),false);
    assert.equal(req.redirect,"error");
  }
});
