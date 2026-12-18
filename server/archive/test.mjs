import test from 'node:test';
import assert from 'node:assert/strict';
import {catalog,movie,allowedLicense,createArchiveServer} from './archive.mjs';
const sample={identifier:'Sintel', title:'Sintel', year:'2010', collection:['open-film-trust'], mediatype:'movies', licenseurl:'http://creativecommons.org/licenses/by/3.0/'};
test('metadata and license filtering',()=>{
 assert.equal(allowedLicense(sample),'https://creativecommons.org/licenses/by/3.0/');
 for(const licenseurl of ['https://creativecommons.org.evil.test/licenses/by/3.0/','http://example.com','https://creativecommons.org/licenses/by-nc/4.0/','https://creativecommons.org/licenses/by/3.0/?x=1']) assert.equal(allowedLicense({...sample,licenseurl}),null);
 assert.equal(movie({...sample,collection:['untrusted']}),null);
 assert.equal(movie({...sample,'access-restricted-item':'true'}),null);
 assert.equal(movie({...sample,title:'XXX porn'}),null);
 assert.equal(movie({...sample,identifier:'../../secret'}),null);
 assert.equal(movie(sample).type_name,'开放动画与电影');
});
test('catalogue requests quote keywords, filter invalid records, and preserve pagination',async()=>{
 let target;
 const q=new URLSearchParams({wd:'cat" OR *:*',pg:'2',t:'3'});
 const result=await catalog(q,async u=>{
   target=new URL(u);return new Response(JSON.stringify({response:{docs:[sample,{...sample,identifier:'forbidden',licenseurl:'https://example.com'}],numFound:49}}));
 });
 assert.equal(target.hostname,'archive.org');
 assert.equal(target.searchParams.get('page'),'2');
 assert.match(target.searchParams.get('q'),/title:"cat\\" OR \*:\*"/);
 assert.equal(result.page,2); assert.equal(result.pagecount,3);assert.equal(result.list.length,1);
 await assert.rejects(()=>catalog(new URLSearchParams({pg:'0'})),/页码/);
 await assert.rejects(()=>catalog(new URLSearchParams({t:'bad'})),/分类/);
});
test('detail selects only eligible direct MP4 and no arbitrary proxy',async()=>{
 const result=await catalog(new URLSearchParams({ids:'Sintel'}),async u=>{
   assert.equal(u.href,'https://archive.org/metadata/Sintel');
   return new Response(JSON.stringify({metadata:sample,files:[
    {name:'../bad.mp4',size:'1234567'},{name:'private.mp4',size:'1234567',private:'true'},
    {name:'valid H264.mp4',size:'1234567',source:'derivative'},{name:'movie.avi',size:'1234567'}
   ]}));
 });
 assert.equal(result.list[0].vod_play_url,'Archive 1$https://archive.org/download/Sintel/valid%20H264.mp4');
 await assert.rejects(()=>catalog(new URLSearchParams({ids:'https://example.com'})),/编号/);
});
test('HTTP health and no general proxy',async t=>{
 const server=createArchiveServer();await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 t.after(()=>server.close());
 const root='http://127.0.0.1:'+server.address().port;
 const h=await fetch(root+'/healthz');assert.equal(h.status,200);assert.equal((await h.json()).ok,true);
 assert.equal((await fetch(root+'/api/proxy?url=https://example.com')).status,404);
 assert.equal((await fetch(root+'/api?pg=0')).status,400);
});
