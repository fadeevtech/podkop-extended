import { cursor } from 'uci';
import { urldecode } from 'luci.http';
let cfg = cursor(getenv('PODKOP_STAGE') || '/etc/config').get_all('podkop','main') || {};
let links = (cfg.proxy_config_type == 'selector' || cfg.proxy_config_type == 'subscription') ? (cfg.selector_proxy_links || []) : [cfg.proxy_string || ''];
if (type(links)=='string') links=[links];
let result = {log:{loglevel:'warning'},inbounds:[],outbounds:[],routing:{rules:[]}};
for(let i=0;i<length(links);i++){
let link=links[i];
if (!match(link,/^vless:\/\/[^#]*[?&]pqv=/)) continue;
if (i>=64) die('Limit exceeded');
let parts = split(split(link, '#')[0], '?');
let addr = match(parts[0], /^vless:\/\/([^@]+)@([^:]+):([0-9]+)$/);
let q = {};
for (let item in split(parts[1], '&')) {
    let pos = index(item, '=');
    if (pos > 0) q[substr(item,0,pos)] = urldecode(substr(item,pos+1));
}
if (!addr || q.type != 'xhttp' || q.security != 'reality' || !q.pqv || !q.pbk || !q.sni)
    die('Expected VLESS XHTTP REALITY with pqv');
let http = { path: q.path || '/', host: q.host || '', mode: q.mode || 'auto' };
if (q.extra) http.extra = json(q.extra);
let reality = { serverName:q.sni, fingerprint:q.fp || 'chrome', password:q.pbk,
    shortId:q.sid || '', spiderX:q.spx || '/', mldsa65Verify:q.pqv };
let user = {id:addr[1], encryption:q.encryption || 'none', flow:q.flow || ''};

let inbound='local-'+i, outbound='remote-'+i;
push(result.inbounds,{tag:inbound,listen:'127.0.0.1',port:11081+i,protocol:'socks',settings:{udp:true,ip:'127.0.0.1'}});
push(result.outbounds,{tag:outbound,protocol:'vless',settings:{vnext:[{address:addr[2],port:int(addr[3]),users:[user]}]},
    streamSettings:{network:'xhttp',security:'reality',realitySettings:reality,xhttpSettings:http}});
push(result.routing.rules,{type:'field',inboundTag:[inbound],outboundTag:outbound});
}
if(length(result.inbounds)) print(sprintf('%J',result));
