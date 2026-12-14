import {test} from "node:test";
import assert from "node:assert/strict";
import {createHandler} from "./index.mjs";

const uid=crypto.randomUUID();
const other=crypto.randomUUID();
const send=(handler,path,body,token="valid")=>handler.fetch(new Request("https://trial.example/"+path,{
  method:"POST",body:JSON.stringify(body),headers:{Authorization:"Bearer "+token}
}));
const verify=async token=>{if(token!=="valid") throw new Error(); return uid;};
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
