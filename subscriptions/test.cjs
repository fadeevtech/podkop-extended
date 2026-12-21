const assert=require('node:assert/strict');
const fs=require('node:fs');
const mod=fs.readFileSync(__dirname+'/subscriptions.js','utf8');
const validate=fs.readFileSync(0,'utf8');
const main=new Function('_',validate.slice(validate.indexOf('function validateShadowsocksUrl'),validate.indexOf('// src/helpers/parseValueList'))+';return {validateProxyUrl}')(x=>x);
const example=[
'vless://11111111-1111-4111-8111-111111111111@test.invalid:443?security=reality&pbk=example&fp=chrome&sni=test.invalid&type=xhttp&mode=stream-up&pqv=demo&extra=%7B%7D#Test',
'trojan://demo@test.invalid:443?security=tls&sni=test.invalid#Demo',
'vless://11111111-1111-4111-8111-111111111111@test.invalid:443?type=ws&security=tls&path=%2Fws&host=test.invalid#WS',
'ss://YWVzLTI1Ni1nY206ZGVtbw==@test.invalid:8388#SS',
'trojan://demo@test.invalid:443?type=ws&security=tls&path=%2Fdemo#TrojanWS'
];
const lines=[...example,example[2],'ignored://bad'].join('\r\n');
const elements=[];
function E(tag,props={},text){const e={tag,...props,text,addEventListener(){},replaceChildren(){},appendChild(){},addEventListener(){}};elements.push(e);return e}
const ui={showModal(){},hideModal(){},addNotification(){}};
const rpc={declare:({method})=>method==="preview"?async text=>({links:lib.parse(text).rows.map(r=>r.link),duplicates:1,skipped:1}):async()=>({data:Buffer.from(lines).toString('base64')})};
const lib=new Function('main','rpc','baseclass','form','ui','E','document',mod)(main,rpc,{extend:x=>x},{},ui,E,{createTextNode:x=>x});
for(const input of [lines,Buffer.from(lines).toString('base64'),Buffer.from(lines).toString('base64url')]){
 const parsed=lib.parse(input);
 assert.equal(parsed.rows.length,5);assert.equal(parsed.duplicates,1);assert.equal(parsed.skipped,1);
}
assert.equal(lib.parse('ss://'+Buffer.from('aes-256-gcm:demo@test.invalid:8388').toString('base64')).rows.length,1);
const fields={proxy_config_type:'subscription',_subscription_source:'',sub_url:'https://example.com/sub',sub_interval:'5',sub_fastest:'0',sub_refresh:'60'};
const saved={proxy_config_type:'url',proxy_string:example[0]};
const options={}, choices={};
const mode={value:(k,v)=>choices[k]=v,formvalue:()=>fields.proxy_config_type,
    isActive:()=>true,parse:()=>fields.proxy_config_type,renderWidget:()=>({querySelector:()=>({remove(){}})})};
lib.attach({option:(_,k)=>options[k]={depends(v){this.dep=v},value(){}},map:{data:{get:(c,s,k)=>saved[k],set:(c,s,k,v)=>saved[k]=v}},getUIElement:(id,k)=>({getValue:()=>fields[k],setValue:v=>fields[k]=v})},mode);
(async()=>{
 assert.equal(choices.subscription,'Подписка');
 const render=()=>options._subscription_panel.renderWidget('main');
 render();
 await assert.rejects(mode.parse('main'),/загрузите подписку/);
 await elements.find(e=>e.text==='Загрузить подписку').click();
 elements.find(e=>e.text==='Импортировать').click();
 assert.equal(mode.parse('main'),'subscription');
 assert.equal(fields.sub_url,'https://example.com/sub');
 assert.deepEqual(saved.selector_proxy_links,example);
 for(const key of ['sub_parallel','sub_new','sub_rank','sub_failover']) assert.ok(options[key]);
 fields.sub_failover='1';
 await assert.rejects(mode.parse('main'),/автопинга/);
 fields.sub_failover='0';
 fields.sub_fastest='1';
 await assert.rejects(mode.parse('main'),/автопинга/);
 elements.find(e=>e.text==='Отметить все').click();
 assert.equal(mode.parse('main'),'subscription');
 assert.equal(saved.sub_ping,'1,2,3,4,5');
 Object.assign(saved,fields);
 render();assert.equal(mode.parse('main'),'subscription');
 assert.equal(saved.sub_ping,'1,2,3,4,5');
 const dmod=fs.readFileSync(__dirname+'/dashboard-subscription.js','utf8');
 let update, refreshes=0;
 const doc={hidden:false}, nodes=[];
 function el(tag,props,children){
    const node={tag,...props,children,isConnected:true,parentElement:{offsetParent:{}},
      replaceChildren(...v){this.children=v},append(...v){this.children=v},addEventListener(){}};
    nodes.push(node);return node;
 }
 const status={enabled:true,version:'1.1.0',labels:['One','Two'],checked:['1','2'],current:'main-1-out',
    fastest:true,stable:true,emergency:true,results:[{id:1,history:[{ts:100,ms:100},{ts:120,ms:null}],ms:null,availability:50,mean:100,jitter:0}]};
 const dash=new Function('rpc','baseclass','E','poll','document','setTimeout',dmod)(
    {declare:()=>async()=>{refreshes++;return status}},{extend:x=>x},el,
    {add(fn,seconds){update=fn;assert.equal(seconds,10)}},doc,fn=>fn());
 dash.render();await update();
 assert.ok(nodes.some(n=>n.tag==='summary'&&n.children.includes('50%')));
 assert.ok(nodes.some(n=>n.tag==='td'&&n.children==='Нет ответа'));
 doc.hidden=true;const before=refreshes;await update();assert.equal(refreshes,before);
 console.log('PASS dashboard history, failure, hidden tab and v1.1 controls');
 console.log('PASS parser, preview, saved subscription, fastest selection guard, checkboxes and reload');
})();
