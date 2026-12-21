/* Shared geometry helpers, no dependencies. */
(function(root){
'use strict';
const maxPoints=20000, maxBytes=5*1024*1024;
function validate(segments){
 if(!Array.isArray(segments)||!segments.length||segments.length>500)throw Error('Traccia assente o troppi segmenti.');
 let count=0;
 for(const seg of segments){if(!Array.isArray(seg)||seg.length<2)throw Error('Ogni segmento richiede almeno due punti.');
 for(const p of seg){if(++count>maxPoints||!Array.isArray(p)||p.length!==3||!Number.isFinite(p[0])||Math.abs(p[0])>90||!Number.isFinite(p[1])||Math.abs(p[1])>180||(p[2]!==null&&(!Number.isFinite(p[2])||p[2]<-500||p[2]>10000)))throw Error('Coordinate o quote non valide, oppure traccia troppo lunga.');}}
 return segments;
}
function distance(a,b){const r=Math.PI/180,dlat=(b[0]-a[0])*r,dlng=(b[1]-a[1])*r;const h=Math.sin(dlat/2)**2+Math.cos(a[0]*r)*Math.cos(b[0]*r)*Math.sin(dlng/2)**2;return 6371008.8*2*Math.asin(Math.sqrt(Math.min(1,h)));}
function metrics(segments){validate(segments);let meters=0,up=0,down=0,alt=true;for(const seg of segments){for(let i=0;i<seg.length;i++){if(seg[i][2]===null)alt=false;if(i){meters+=distance(seg[i-1],seg[i]);if(seg[i][2]!==null&&seg[i-1][2]!==null){const d=seg[i][2]-seg[i-1][2];up+=Math.max(d,0);down+=Math.max(-d,0)}}}}return {meters:Math.round(meters),up:alt?Math.round(up):null,down:alt?Math.round(down):null};}
function parseGPX(xml,Parser=root.DOMParser){
 if(typeof xml!=='string'||new TextEncoder().encode(xml).length>maxBytes||/<!\s*(DOCTYPE|ENTITY)/i.test(xml))throw Error('GPX non valido o troppo grande.');
 const doc=new Parser().parseFromString(xml,'application/xml'),g=doc.documentElement;
 if(g.localName!=='gpx'||doc.getElementsByTagNameNS('*','parsererror').length)throw Error('File GPX malformato.');
 const children=(el,n)=>[...el.children].filter(x=>x.localName===n);
 const pt=p=>{const lat=p.getAttribute('lat'),lon=p.getAttribute('lon'),ele=children(p,'ele')[0]?.textContent.trim();if(!lat?.trim()||!lon?.trim())throw Error('Coordinate mancanti.');return [Number(lat),Number(lon),ele?Number(ele):null]};
 const segments=children(g,'trk').flatMap(t=>children(t,'trkseg').map(s=>children(s,'trkpt').map(pt)));
 if(!segments.length)segments.push(...children(g,'rte').map(r=>children(r,'rtept').map(pt)));
 return validate(segments);
}
function trim(segments,first,last){validate(segments);const total=segments.reduce((n,s)=>n+s.length,0);if(!Number.isInteger(first)||!Number.isInteger(last)||first<0||last<0||first+last>=total-1)throw Error('Ritaglio non valido.');let offset=0;const out=[];for(const seg of segments){const from=Math.max(0,first-offset),to=Math.min(seg.length,total-last-offset);if(to-from>=2)out.push(seg.slice(from,to));offset+=seg.length;}return validate(out);}
function osmCandidates(data){if(!Array.isArray(data?.elements))throw Error('Estratto Overpass non valido.');const result=[];for(const e of data.elements){const t=e.tags||{};if(e.type!=='way'||!t['mtb:scale']||['private','no','customers','permit'].includes(t.access)||['private','no','customers','permit'].includes(t.bicycle)||!Array.isArray(e.geometry))continue;try{const segments=validate([e.geometry.map(p=>[p.lat,p.lon,null])]);result.push({external_id:'way/'+e.id,name:String(t.name||'Sentiero MTB').slice(0,120),segments,tags:t,source:'OpenStreetMap',license:'ODbL-1.0',source_version:e.version||null,area:'Viterbo - da verificare'});}catch{}}return result;}
const api={validate,metrics,parseGPX,trim,osmCandidates,maxBytes,maxPoints};if(typeof module!=='undefined')module.exports=api;else root.UFTrails=api;
})(typeof globalThis!=='undefined'?globalThis:this);
