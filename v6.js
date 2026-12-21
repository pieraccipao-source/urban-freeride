/* V6 extension to the existing V5.3 interface. */
'use strict';
let trails=[],trailLayer,previewMap,previewLine,rawSegments=[],currentSegments=[],drawing=false,osmRows=[],captchaWidget=null;
let submissionId=null,submissionSignature=null;
function configureRider(){
 $('share-panel').hidden=false;
 $('share-app').onclick=async()=>{
  const url=new URL('./',location.href).href;
  const info=$('share-info');
  try{
   if(navigator.share){await navigator.share({title:'Urban Freeride',text:'Scopri gli spot e i percorsi MTB della nostra community. Accedi con il tuo account abilitato.',url});return;}
   await navigator.clipboard.writeText(url);
   info.textContent='Link copiato. Incollalo nella chat dei tuoi amici.';
  }catch(err){
   if(err.name!=='AbortError')info.textContent='Copia questo link: '+url;
  }
 };
 $('logout').hidden=false;$('photo-form').hidden=false;$('v6-pass-guest').hidden=true;$('v6-preferences').hidden=false;
}
function enterGuest(){
 me=null;$('login').hidden=true;$('phone').hidden=false;$('logout').hidden=true;$('who').textContent='Visitatore';$('photo-form').hidden=true;$('v6-pass-guest').hidden=false;$('v6-preferences').hidden=true;$('admin-link').hidden=true;
 return refreshGuest();
}
async function refreshGuest(){
 const rows=await q(db.rpc('v6_public_content'));spots=rows.spots||[];media=rows.media||[];allComments=[];myFlags.clear();myRequests.clear();myLikes.clear();updateProvinceOptions();renderFeed();renderExplore();await UFV6.loadTrails();if($('screen-map').classList.contains('active'))drawMap();
}
async function captchaToken(host,required=false){
 const key=window.UF_V6_CONFIG.turnstileSiteKey;
 if(!key){if(required)throw Error('Invio ospite non ancora abilitato in questo ambiente di prova.');return undefined;}
 if(!window.turnstile){
  await new Promise((resolve,reject)=>{const s=document.createElement('script');s.src='https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';s.onload=resolve;s.onerror=()=>reject(Error('Controllo anti-spam non disponibile'));document.head.append(s)});
 }
 const token=await new Promise((resolve,reject)=>{if(captchaWidget!==null)turnstile.remove(captchaWidget);captchaWidget=turnstile.render(host,{sitekey:key,callback:resolve,'error-callback':()=>reject(Error('Controllo anti-spam fallito')),'expired-callback':()=>reject(Error('Controllo scaduto, riprova'))});host.scrollIntoView({block:'center'});});
 turnstile.remove(captchaWidget);captchaWidget=null;return token;
}
async function ensureContributor(){
 const {session}=await q(db.auth.getSession());
 if(session&&me?.active&&session.user.id===me.id)return;
 if(window.UF_V6_CONFIG.privateBeta)throw Error('Accedi di nuovo.');
 if(session?.user.is_anonymous)return;
 const token=await captchaToken($('v6-captcha'),true);
 await q(db.auth.signInAnonymously({options:{captchaToken:token}}));
}
const loginCaptcha=element('div');$('login').append(loginCaptcha);
window.ufAuthCaptcha=()=>captchaToken(loginCaptcha,false);
async function compress64(file){
 if(file.size>25*1024*1024)throw Error('Foto originale troppo grande (max 25 MB).');
 const bmp=await createImageBitmap(file);const canvas=document.createElement('canvas'),scale=Math.min(1,1280/Math.max(bmp.width,bmp.height));canvas.width=Math.max(1,Math.round(bmp.width*scale));canvas.height=Math.max(1,Math.round(bmp.height*scale));canvas.getContext('2d').drawImage(bmp,0,0,canvas.width,canvas.height);bmp.close();
 for(const quality of [.82,.65,.45]){const data=canvas.toDataURL('image/jpeg',quality).split(',')[1];if(data&&data.length<=1000000)return data;}throw Error('Foto troppo grande dopo la compressione.');
}
async function submitV6(kind,payload,photos=[]){
 await ensureContributor();
 const signature=JSON.stringify([kind,payload,photos]);
 if(signature!==submissionSignature){submissionId=crypto.randomUUID();submissionSignature=signature;}
 await q(db.rpc('v6_submit',{request_id:submissionId,kind,payload,photos}));
 submissionId=null;submissionSignature=null;msg('Proposta ricevuta. Sarà visibile dopo la moderazione.');
}
function metricText(seg){const m=UFTrails.metrics(seg);return (m.meters/1000).toFixed(2)+' km · '+(m.up===null?'Dislivello non disponibile':'+'+m.up+' m / −'+m.down+' m (stima da quote GPX)');}
function trailCard(t){const a=element('article','panel');a.append(element('h3','',t.name),element('p','muted',t.category+' · '+metricText(t.segments)),element('p','muted','Difficoltà: '+(t.difficulty||'Da verificare')+' · '+(t.source==='OpenStreetMap'?'OpenStreetMap · ODbL':'Community')+' · Non verificato'),element('p','muted','Verifica accessi, condizioni e divieti prima di partire.'));if(t.source==='OpenStreetMap'){const l=element('a','','© OpenStreetMap contributors');l.href='https://www.openstreetmap.org/copyright';l.target='_blank';l.rel='noopener noreferrer';a.append(l)}a.append(action('Vedi sulla mappa',async()=>{if(['urban','park'].includes($('v6-layer').value))$('v6-layer').value='all';go('screen-map');setTimeout(()=>{if(map)map.fitBounds(L.polyline(t.segments.map(s=>s.map(p=>p.slice(0,2)))).getBounds(),{padding:[24,24]})},180)}));a.append(action('Segnala',async()=>{const reason=prompt('Motivo della segnalazione (accessi, sicurezza, privacy…)');if(!reason?.trim())return;await submitV6('report',{target:t.id,target_type:'trail',reason:reason.trim().slice(0,500)});}));
 if(me?.id)a.append(action('Salva percorso',async()=>{await q(db.rpc('v6_save_trail',{target:t.id}));msg('Percorso salvato');await loadPersonal()}));return a;}
async function loadPersonal(){if(!me?.id)return;try{const data=await q(db.rpc('v6_personal'));$('v6-ranking-opt').checked=!!data.ranking_opt;$('v6-own').replaceChildren(element('h2','','Nuove proposte'),...data.proposals.map(p=>element('p','muted',p.name+' · '+statusLabel(p.status))));$('v6-saved').replaceChildren(element('h2','','Percorsi salvati'),...data.saved.map(t=>trailCard(t)));}catch(e){msg('Rider Pass V6: '+e.message)}}
function renderTrails(){const host=$('v6-trail-list');if(!host)return;host.replaceChildren();if(['urban','park'].includes($('v6-layer').value))return;host.append(element('h2','','Percorsi Trail'));if(!trails.length)host.append(element('p','muted','Nessun percorso approvato.'));else host.append(...trails.map(trailCard));}
function drawTrails(){if(!map)return;trailLayer?.remove();trailLayer=L.layerGroup().addTo(map);if(['urban','park'].includes($('v6-layer').value))return;for(const t of trails){const line=L.polyline(t.segments.map(s=>s.map(p=>p.slice(0,2))),{color:'#5bd6a2',weight:5}).addTo(trailLayer);const card=element('div');card.append(element('b','',t.name),element('p','',metricText(t.segments)),element('p','muted','Non verificato'));line.bindPopup(card);}}
function preview(){if(!previewMap){previewMap=makeMap('v6-preview',[42.417,12.105],13);previewMap.on('click',e=>{if(!drawing)return;rawSegments[0].push([e.latlng.lat,e.latlng.lng,null]);currentSegments=rawSegments;showPreview(false)});}setTimeout(()=>{previewMap.invalidateSize();showPreview()},80);}
function showPreview(fit=true){if(!previewMap)return;previewLine?.remove();const coords=currentSegments.map(s=>s.map(p=>p.slice(0,2)));if(coords.flat().length){previewLine=L.polyline(coords,{color:'#5bd6a2',weight:5}).addTo(previewMap);if(fit)previewMap.fitBounds(previewLine.getBounds(),{padding:[25,25],maxZoom:17});}try{$('v6-metrics').textContent=metricText(currentSegments)}catch{$('v6-metrics').textContent='Seleziona almeno due punti.'}}
async function review(){
 if(!admin||!me?.id)return;
 const host=$('v6-review');let rows;try{rows=await q(db.rpc('v6_review_queue'));}catch(e){host.textContent='Migrazione V6 non disponibile: '+e.message;return;}
 host.replaceChildren();
 for(const r of rows){const a=element('article','review-card'),p=r.payload;a.append(element('h3','',p.name||p.reason||r.kind),element('p','muted',r.kind+' · '+formatDate(r.created_at)));if(r.kind==='spot'){a.append(element('p','',[p.category,p.city,p.province,p.latitude+', '+p.longitude,p.description].filter(Boolean).join(' · ')));for(const photo of r.photos){const im=element('img');im.alt='Foto da verificare';im.src='data:image/jpeg;base64,'+photo;a.append(im)}}if(r.kind==='trail'){a.append(element('p','',metricText(p.segments)+' · '+p.source));const el=element('div','map review-map');a.append(el);host.append(a);const m=makeMap(el,p.segments[0][0].slice(0,2),13),line=L.polyline(p.segments.map(s=>s.map(x=>x.slice(0,2)))).addTo(m);m.fitBounds(line.getBounds(),{maxZoom:16});adminMaps.push(m);}
 const title=element('input');title.value=p.name||'';title.maxLength=120;title.placeholder='Nome corretto';if(r.kind!=='report')a.append(title);const reason=element('input');reason.placeholder='Motivazione';a.append(reason);for(const decision of ['approved','rejected']){a.append(action(decision==='approved'?'Approva':'Respingi',async()=>{if(!reason.value.trim())throw Error('Inserisci la motivazione');await q(db.rpc('v6_decide',{target:r.id,decision,why:reason.value.trim(),corrected_name:title.value.trim()}));msg('Decisione registrata');await refresh();},decision==='approved'?'approve':'reject'));}host.append(a);
 }if(!rows.length)host.textContent='Nessuna nuova proposta in attesa.';
}
const UFV6=window.UFV6={review,drawTrails,layers:()=>trailLayer?.getLayers()||[],async reportSpot(id){const reason=prompt('Motivo della segnalazione (accessi, sicurezza, privacy…)');if(reason?.trim())await submitV6('report',{target:id,target_type:'spot',reason:reason.trim().slice(0,500)});},async loadTrails(){try{trails=await q(db.rpc('v6_trails'));renderTrails();drawTrails();if(map)fitMap();await loadPersonal()}catch(e){msg('Trail non disponibili: '+e.message)}}};
if(admin){
 $('v6-osm').onchange=run(async()=>{const file=$('v6-osm').files[0];if(!file||file.size>UFTrails.maxBytes)throw Error('Estratto massimo 5 MB');osmRows=UFTrails.osmCandidates(JSON.parse(await file.text())).slice(0,100);$('v6-osm-preview').replaceChildren(element('p','',osmRows.length+' candidati · massimo 100 per lotto'),...osmRows.map(t=>element('p','muted',t.external_id+' · '+t.name+' · '+metricText(t.segments))));$('v6-import').disabled=!osmRows.length;});
 $('v6-import').onclick=run(async()=>{if(!confirm('Confermi provenienza OSM, licenza ODbL e revisione del territorio?'))return;$('v6-import').disabled=true;try{const batch=crypto.randomUUID();$('v6-batch').value=batch;let added=0;for(const t of osmRows){const res=await q(db.rpc('v6_import_osm',{batch,payload:{...t,category:'Single track'}}));if(res)added++;}$('v6-batch').value=batch;msg('Lotto '+batch+': '+added+' inseriti, '+(osmRows.length-added)+' duplicati.');await refresh()}finally{$('v6-import').disabled=false}});
 $('v6-rollback').onclick=run(async()=>{if(!confirm('Annullare esclusivamente i percorsi di questo lotto?'))return;await q(db.rpc('v6_rollback_batch',{batch:$('v6-batch').value.trim()}));await refresh();msg('Lotto annullato');});
}else{
 if(window.UF_V6_CONFIG.privateBeta){
  $('guest-mode').hidden=true;
  $('login').querySelector('h1').textContent='Entra nella crew.';
  $('login').querySelector('p:not(.eyebrow)').textContent='Accesso su invito. Usa l’email e la password del tuo account Urban Freeride.';
 }
 $('guest-mode').onclick=run(enterGuest);$('v6-login').onclick=()=>{$('phone').hidden=true;$('login').hidden=false;};
 $('magic-link').hidden=!window.UF_V6_CONFIG.emailLink;$('magic-link').onclick=run(async()=>{if(!$('email').reportValidity())return;await q(db.auth.signInWithOtp({email:$('email').value.trim(),options:{shouldCreateUser:false,captchaToken:await window.ufAuthCaptcha(),emailRedirectTo:new URL('./',location.href).href}}));msg('Se autorizzato riceverai un link.');});
 $('v6-ranking-opt').onchange=run(async()=>{await q(db.rpc('v6_set_ranking',{enabled:$('v6-ranking-opt').checked}));msg('Preferenza classifica salvata.')});
 $('v6-layer').onchange=()=>{renderExplore();renderTrails();drawMap(true)};
 $('v6-urban').onclick=()=>{if($('spot-form').elements.c.value==='Bike Park')$('spot-form').elements.c.value='Scalinata';parkTitle();$('spot-form').hidden=false;$('v6-trail-form').hidden=true;$('photo-form').hidden=!me?.id};
 $('v6-trail').onclick=()=>{$('spot-form').hidden=true;$('photo-form').hidden=true;$('v6-trail-form').hidden=false;preview()};
 $('v6-gpx').onchange=run(async()=>{const f=$('v6-gpx').files[0];if(!f||f.size>UFTrails.maxBytes)throw Error('GPX massimo 5 MB.');rawSegments=[];currentSegments=[];showPreview();rawSegments=UFTrails.parseGPX(await f.text());currentSegments=rawSegments;drawing=false;showPreview()});
 $('v6-draw').onclick=()=>{if(currentSegments.length&&!confirm('Sostituire la traccia corrente?'))return;rawSegments=[[]];currentSegments=rawSegments;drawing=true;showPreview(false)};
 $('v6-undo').onclick=()=>{if(drawing){rawSegments[0].pop();showPreview(false)}};
 $('v6-trim').onclick=run(async()=>{currentSegments=UFTrails.trim(rawSegments,Number($('v6-trim-start').value),Number($('v6-trim-end').value));drawing=false;showPreview()});
 $('v6-trail-form').onsubmit=run(async()=>{const b=$('v6-trail-form').querySelector('.primary');b.disabled=true;try{UFTrails.validate(currentSegments);await submitV6('trail',{name:$('v6-trail-name').value.trim()||$('v6-trail-kind').value,category:$('v6-trail-kind').value,difficulty:$('v6-difficulty').value,segments:currentSegments,source:'Community',legal_access:$('v6-trail-consent').checked});$('v6-trail-form').reset();rawSegments=[];currentSegments=[];showPreview()}finally{b.disabled=false}});
 $('spot-form').onsubmit=run(async()=>{const f=$('spot-form'),v=f.elements,b=f.querySelector('.primary');b.disabled=true;try{const files=[...$('spot-photos').files];if(!files.length||files.length>4)throw Error('Scegli da 1 a 4 foto');const payload={name:v.n.value.trim()||v.c.value,category:v.c.value,description:v.d.value.trim(),city:v.city.value.trim()||'Da verificare',province:v.province.value.trim()||'Da verificare',region:v.region.value.trim()||'Da verificare',difficulty:v.difficulty.value,latitude:parseCoordinate(v.lat.value,'lat'),longitude:parseCoordinate(v.lng.value,'lng'),legal_access:$('legal-access').checked};const photos=[];for(const file of files){msg('Preparazione foto '+(photos.length+1)+'/'+files.length);photos.push(await compress64(file));}msg('Invio in moderazione…');await submitV6('spot',payload,photos);f.reset();parkTitle();$('spot-previews').replaceChildren();$('gps-status').textContent='';pickerMarker?.remove();if(me?.id)await loadPersonal()}finally{b.disabled=false}});
}
run(boot)();
