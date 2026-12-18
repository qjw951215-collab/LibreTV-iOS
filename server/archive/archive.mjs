import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';

const ORIGIN = 'https://archive.org';
const RIGHTS = [
  'publicdomain/mark/1.0/', 'publicdomain/zero/1.0/',
  'licenses/by/3.0/', 'licenses/by/4.0/',
  'licenses/by-sa/3.0/', 'licenses/by-sa/4.0/',
];
const LICENSE_QUERY = RIGHTS.flatMap(p => ['http','https'].map(s => `licenseurl:"${s}://creativecommons.org/${p}"`)).join(' OR ');
const CATS = [
  { id: '1', name: '经典电影', clause: '(collection:feature_films AND year:[1888 TO 1930])' },
  { id: '2', name: '历史与纪录片', clause: '(collection:prelinger OR collection:FedFlix OR collection:usnationalarchives)' },
  { id: '3', name: '开放动画与电影', clause: '(collection:open-film-trust OR (collection:animationandcartoons AND year:[1888 TO 1930]))' },
];
const BLOCK = /(?:\b(?:porn(?:ography)?|xxx|erotica|nudist|nude|nudity|sexploitation|adult film|adult content|explicit sex|hentai)\b|色情|成人视频|裸体|情色|三级片|无码|有码)/i;
const ID = /^[A-Za-z0-9][A-Za-z0-9_.-]{0,199}$/;
const vals = x => Array.isArray(x) ? x : x == null ? [] : [x];
const str = x => vals(x).map(String).join(' ').trim();
const tidy = (x,n=240) => str(x).replace(/<[^>]*>/g,' ').replace(/[\x00-\x1f\x7f]/g,' ').replace(/\s+/g,' ').trim().slice(0,n);
const truth = x => /^(true|1|yes)$/i.test(str(x));

export function allowedLicense(m) {
  for (const raw of vals(m.licenseurl)) {
    try {
      const u = new URL(raw);
      if (['http:','https:'].includes(u.protocol) && u.hostname.toLowerCase() === 'creativecommons.org' &&
          !u.username && !u.password && !u.search && !u.hash && RIGHTS.includes(u.pathname.replace(/^\//,'')))
        return 'https://creativecommons.org' + u.pathname;
    } catch {}
  }
  return null;
}

function yearOf(m) {
  for (const value of [m.year,m.date,m.title]) {
    const match = str(value).match(/\b(18\d{2}|19\d{2}|20\d{2})\b/);
    if (match) return Number(match[1]);
  }
  return null;
}
function category(m) {
  const coll = vals(m.collection).map(x => String(x).toLowerCase());
  const year = yearOf(m);
  const classic = year !== null && year >= 1888 && year <= 1930;
  if (coll.includes('open-film-trust') || (classic && coll.includes('animationandcartoons'))) return CATS[2];
  if (coll.some(c => ['prelinger','fedflix','usnationalarchives'].includes(c))) return CATS[1];
  if (classic && coll.includes('feature_films')) return CATS[0];
  return null;
}
function safeFilm(m) {
  return m && str(m.mediatype) === 'movies' &&
    !truth(m['access-restricted-item']) && !truth(m.isAdult) && !truth(m['is-adult']) &&
    !BLOCK.test([m.title,m.subject,m.description].map(str).join(' ')) &&
    allowedLicense(m) && category(m);
}
export function movie(m,id=String(m.identifier || '')) {
  if (!ID.test(id) || !safeFilm(m)) return null;
  const cat = category(m);
  const title = tidy(m.title);
  if (!title) return null;
  return {
    vod_id:id, vod_name:title, vod_pic:`${ORIGIN}/services/img/${encodeURIComponent(id)}`,
    vod_year: String(yearOf(m) || ''), type_id:cat.id, type_name:cat.name,
    vod_remarks:'开放授权标注 · Archive', vod_director:tidy(m.director),
    vod_actor:tidy(m.creator), vod_content:tidy(m.description,1200),
    vod_play_from:'Internet Archive', vod_play_url:'',
    license_url:allowedLicense(m), source_url:`${ORIGIN}/details/${encodeURIComponent(id)}`, isAdult:false,
  };
}
function searchURL(params) {
  const categoryId = params.get('t');
  const cat = categoryId && CATS.find(x => x.id === categoryId);
  if (categoryId && !cat) throw Object.assign(new Error('未知分类'),{ status:400 });
  const raw = (params.get('wd') || '').trim();
  if (raw.length > 80 || /[\x00-\x1f\x7f]/.test(raw)) throw Object.assign(new Error('关键词无效'),{status:400});
  const pageValue = params.get('pg') || '1';
  if (!/^\d{1,4}$/.test(pageValue) || +pageValue < 1 || +pageValue > 1000) throw Object.assign(new Error('页码无效'),{status:400});
  const page = +pageValue;
  const scope = cat?.clause || '('+CATS.map(c=>c.clause).join(' OR ')+')';
  const escaped = raw.replace(/(["\\])/g,'\\$1');
  const q = `mediatype:movies AND ${scope} AND (${LICENSE_QUERY}) AND format:("MPEG4" OR "h.264" OR "512Kb MPEG4" OR "h.264 HD")` +
    (escaped ? ` AND (title:"${escaped}" OR subject:"${escaped}")` : '');
  const u = new URL('/advancedsearch.php',ORIGIN);
  u.searchParams.set('q',q);
  for (const f of ['identifier','title','licenseurl','year','date','collection','mediatype','subject','access-restricted-item','isAdult']) u.searchParams.append('fl[]',f);
  u.searchParams.set('rows','24');
  u.searchParams.set('page',String(page));
  u.searchParams.set('output','json');
  u.searchParams.append('sort[]','downloads desc');
  return { u,page };
}
const cache = new Map();
const pending = new Map();
const MAX_ENTRIES=120;
async function fetchJSON(u, fetcher=fetch) {
  const key=u.toString(), now=Date.now(), hit=cache.get(key);
  if (hit && hit.until>now) return hit.value;
  if (pending.has(key)) return pending.get(key);
  if(pending.size >= 12) throw Object.assign(new Error('请求繁忙，请稍后再试'),{status:503});
  const task=(async()=>{
    const res=await fetcher(u,{headers:{Accept:'application/json','User-Agent':'LibreTV-Archive-Personal/1.0'},signal:AbortSignal.timeout(12000),redirect:'error'});
    if (!res.ok) throw Object.assign(new Error('Archive 暂时不可用'),{status:503});
    const MAX_BYTES = 4 * 1024 * 1024;
    if (Number(res.headers.get('content-length') || 0)>MAX_BYTES) throw new Error('Archive response too large');
    const chunks = []; let size = 0;
    for await (const chunk of res.body) {
      size += chunk.byteLength;
      if (size>MAX_BYTES) throw new Error('Archive response too large');
      chunks.push(Buffer.from(chunk));
    }
    const data=JSON.parse(Buffer.concat(chunks).toString('utf8'));
    if (data.error) throw Object.assign(new Error('Archive 查询暂时不可用'),{status:503});
    if (size<=512*1024) {
      if (cache.size>=MAX_ENTRIES) cache.delete(cache.keys().next().value);
      cache.set(key,{until:Date.now()+300000,value:data});
    }
    return data;
  })();
  pending.set(key,task);
  try{return await task;}finally{pending.delete(key);}
}
function directVideos(files,id) {
  return vals(files).filter(f=>f && !truth(f.private) && !truth(f.restricted) &&
      typeof f.name==='string' && /\.mp4$/i.test(f.name) &&
      +f.size>=100000 && !f.name.split('/').some(s=>!s||s==='.'||s==='..'))
    .sort((a,b)=>Number(b.source==='derivative')-Number(a.source==='derivative') || Number(a.size)-Number(b.size))
    .slice(0,1).map((f,i)=>`Archive ${i+1}$${ORIGIN}/download/${encodeURIComponent(id)}/${f.name.split('/').map(encodeURIComponent).join('/')}`);
}
export async function catalog(params,fetcher=fetch) {
  const ids=params.get('ids');
  const classes=CATS.map(c=>({type_id:c.id,type_name:c.name}));
  if (ids) {
    const requested=ids.split(',').map(x=>x.trim());
    if (requested.length>4 || requested.some(x=>!ID.test(x))) throw Object.assign(new Error('影片编号无效'),{status:400});
    const result=await Promise.all(requested.map(async id=>{
      const item=await fetchJSON(new URL('/metadata/'+encodeURIComponent(id),ORIGIN),fetcher);
      if (!item.metadata || truth(item.is_dark) || truth(item.restricted)) return null;
      const m=movie(item.metadata,id); if(!m) return null;
      m.vod_play_url=directVideos(item.files,id).join('#');
      return m;
    }));
    const list=result.filter(Boolean);
    return {code:1,msg:'ok',page:1,pagecount:1,limit:4,total:list.length,class:classes,list};
  }
  const {u,page}=searchURL(params);
  const data=await fetchJSON(u,fetcher);
  const response=data.response;
  if (!response || !Array.isArray(response.docs)) throw Object.assign(new Error('目录响应异常'),{status:503});
  const list=response.docs.map(m=>movie(m)).filter(Boolean);
  const total=Math.max(0,Number(response.numFound)||0);
  return { code:1,msg:'ok',page,pagecount:Math.max(1,Math.min(1000,Math.ceil(total/24))),limit:24,total,class:classes,list };
}
const limits=new Map();
function rate(req) {
  const key=String(req.headers['x-forwarded-for']||req.socket.remoteAddress||'').split(',')[0].trim();
  const now=Date.now(), old=limits.get(key);
  if(!old || now-old.since>60000) {
    if(limits.size>=1500) limits.delete(limits.keys().next().value);
    limits.set(key,{since:now,n:1}); return true;
  }
  return ++old.n<=45;
}
export function createArchiveServer() {
  return createServer(async (req,res)=>{
    const send=(status,value)=>{res.writeHead(status,{'content-type':'application/json; charset=utf-8','access-control-allow-origin':'*','cache-control':status===200?'public,max-age=60':'no-store','x-content-type-options':'nosniff'});res.end(JSON.stringify(value));};
    let u; try { u=new URL(req.url,'http://localhost'); } catch { return send(400,{code:0,msg:'请求无效'}); }
    if(req.method!=='GET') return send(405,{code:0,msg:'仅支持 GET'});
    if(u.pathname==='/healthz') return send(200,{ok:true,service:'libretv-archive',version:1});
    if(!['/api','/api.php/provide/vod','/api/'].includes(u.pathname)) return send(404,{code:0,msg:'Not found'});
    if(!rate(req)) return send(429,{code:0,msg:'请求过多，请稍后再试'});
    try { return send(200,await catalog(u.searchParams)); }
    catch(e){return send(e.status||503,{code:0,msg:e.status===400?e.message:'Archive 暂时不可用，请稍后再试'});}
  });
}
if(process.argv[1] && import.meta.url===pathToFileURL(process.argv[1]).href) {
  const port=Number(process.env.PORT||8080);
  createArchiveServer().listen(port,'0.0.0.0',()=>console.log('Archive metadata API listening on',port));
}
