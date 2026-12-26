// 本物の受付に、アプリ役とAI役の両方でつないで確かめる（作った受付は最後に消す）。
// 使い方: npm i --no-save @modelcontextprotocol/client@2.6.0 @modelcontextprotocol/sdk@1.32.3 && node Tools/connector-e2e.mjs
import { Client as NewClient, StreamableHTTPClientTransport as NewT } from '@modelcontextprotocol/client';
import { Client as OldClient } from '@modelcontextprotocol/sdk/client/index.js';
import { StreamableHTTPClientTransport as OldT } from '@modelcontextprotocol/sdk/client/streamableHttp.js';
const BASE='https://nrsrzantnjzcspiiakdh.supabase.co/functions/v1/connector';
const app=async(body,key)=>{const r=await fetch(BASE,{method:'POST',headers:{'content-type':'application/json',...(key?{'x-device-key':key}:{})},body:JSON.stringify(body)});return{status:r.status,body:await r.json()}};
const ok=(n,c,x='')=>{console.log(c?'OK  ':'NG  ',n,c?'':x);if(!c)process.exitCode=1};
const prof={timeZone:'Asia/Tokyo',goalMinutes:1380};
const mk=async(C,T,url,o)=>{const c=new C({name:'t',version:'1'},o);await c.connect(new T(new URL(url)));return c};
const day=new Date(Date.now()+9*36e5+864e5).toISOString().slice(0,10);
const t=r=>r.content[0].text;
const a=(await app({action:'create',...prof})).body, b=(await app({action:'create',...prof})).body;
ok('create',/\/mcp\/[\w-]{32}$/.test(a.url)&&a.deviceKey.length===32&&a.url!==b.url);
for(const [n,C,T,o] of [['old',OldClient,OldT],['new',NewClient,NewT,{versionNegotiation:{mode:'auto'}}]]){
  const c=await mk(C,T,a.url,o);
  if(n==='new')console.log('protocol',c.getNegotiatedProtocolVersion?.());
  const tools=(await c.listTools()).tools.map(x=>x.name).join();
  ok(n+' tools',tools==='get_today,add_plans,cancel_plans',tools);
  const info=JSON.parse(t(await c.callTool({name:'get_today',arguments:{}})));
  if(n==='old')console.log(info); ok(n+' today',info.time_zone==='Asia/Tokyo'&&info.wants_to_finish_by==='23:00');
  const bad=await c.callTool({name:'add_plans',arguments:{plans:[{title:'x',start:day+'T10:00',end:day+'T09:00'}]}});
  ok(n+' bad plan refused',bad.isError===true,JSON.stringify(bad));
  const r=await c.callTool({name:'add_plans',arguments:{plans:[{title:'企画書',start:day+'T09:00',end:day+'T10:30'},{title:'返信',start:day+'T10:30',end:day+'T11:00'}],replace_days:n==='new'}});
  ok(n+' add',!r.isError,t(r)); if(n==='old')console.log(t(r));
  if(n==='new'){const id=t(await c.callTool({name:'add_plans',arguments:{plans:[{title:'取り消す',start:day+'T12:00',end:day+'T13:00'}]}})).match(/batch_id: (\S+)/)[1];
    const other=await mk(NewClient,NewT,b.url,o);
    ok('other person cannot cancel',(await other.callTool({name:'cancel_plans',arguments:{batch_id:id}})).isError===true);
    ok('cancel',t(await c.callTool({name:'cancel_plans',arguments:{batch_id:id}}))==='Canceled.');}
}
let p=await app({action:'pull',...prof},a.deviceKey);
ok('pull 2 batches',p.body.batches?.length===2&&p.body.batches[1].replacesDays===true&&p.body.batches[0].plans[0].start===new Date(day+'T09:00+09:00').toISOString(),JSON.stringify(p));
ok('other device sees none',(await app({action:'pull',...prof},b.deviceKey)).body.batches.length===0);
await app({action:'ack',ids:p.body.batches.map(x=>x.id)},b.deviceKey);
ok('other device cannot ack',(await app({action:'pull',...prof},a.deviceKey)).body.batches.length===2);
await app({action:'ack',ids:p.body.batches.map(x=>x.id)},a.deviceKey);
ok('ack clears',(await app({action:'pull',...prof},a.deviceKey)).body.batches.length===0);
ok('url token is not device key',(await app({action:'pull',...prof},a.url.split('/').pop())).status===401);
ok('no key 401',(await app({action:'pull',...prof})).status===401);
ok('bad zone 400',(await app({action:'create',timeZone:'x',goalMinutes:1})).status===400);
const nu=(await app({action:'rotate'},a.deviceKey)).body.url;
ok('old url dead',(await fetch(a.url,{method:'POST',body:'{}',headers:{'content-type':'application/json'}})).status===404);
ok('new url works',(await (await mk(OldClient,OldT,nu)).listTools()).tools.length===3);
for(const k of [a,b])ok('delete',(await app({action:'delete'},k.deviceKey)).body.ok);
ok('deleted url dead',(await fetch(nu,{method:'POST',body:'{}',headers:{'content-type':'application/json'}})).status===404);
process.exit();
