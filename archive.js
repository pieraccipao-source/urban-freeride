// Private moderation: only approved items and records archived by this tool.
(()=>{
 if(!admin)return;
 const labels={spots:'Spot',media:'Post',comments:'Commento',v6_spot:'Spot',v6_photo:'Foto',v6_trail:'Percorso'};
 const host=$('archive-list'),search=$('archive-search'),filter=$('archive-kind');
 let removed=false,rows=[],page=0,seq=0,busy=false;
 const pageSize=15;
 async function change(row){
  if(busy)return;
  const restore=removed;
  const warning=labels[row.kind]==='Spot'?' Anche le foto e i commenti collegati seguiranno la visibilità dello spot.':row.kind==='media'||row.kind==='v6_photo'?' Lo spot resterà sulla mappa.':'';
  const reason=restore?'Ripristino dal cestino':$('archive-reason').value;
  if(!confirm((restore?'Ripristinare':'Spostare nel cestino')+' «'+row.title+'»?'+warning+(restore?'':' Potrai ripristinare il contenuto.')))return;
  busy=true;
  try{
   await q(db.rpc('uf_admin_archive',{item_kind:row.kind,item_id:row.id,restore,reason}));
   msg(restore?'Contenuto ripristinato.':'Spostato nel cestino.');
   await load();
   await refresh();
  }finally{busy=false}
 }
 function draw(){
  const query=search.value.trim().toLocaleLowerCase('it');
  const matched=rows.filter(r=>Boolean(r.archived_at)===removed&&(removed||!r.blocked)&&(!filter.value||filter.value.split(',').includes(r.kind))&&[r.title,r.detail,formatDate(r.created_at)].join(' ').toLocaleLowerCase('it').includes(query));
  page=Math.max(0,Math.min(page,Math.ceil(matched.length/pageSize)-1));
  host.replaceChildren();
  $('archive-total').textContent=matched.length===1?'1 risultato':matched.length+' risultati';
  $('archive-reason-wrap').hidden=removed;
  $('archive-prev').hidden=!page;
  $('archive-next').hidden=(page+1)*pageSize>=matched.length;
  if(!matched.length)host.append(element('p','empty',query||filter.value?'Nessun risultato.':removed?'Il cestino è vuoto.':'Nessun contenuto pubblicato.'));
  for(const row of matched.slice(page*pageSize,page*pageSize+pageSize)){
   const a=element('article','review-card');
   a.append(element('small','muted',labels[row.kind]+' · '+formatDate(row.created_at)),element('h3','',row.title),element('p','muted',row.detail));
   if(row.photo)placePhoto(a,{media_url:row.photo,caption:row.title});
   if(removed)a.append(element('small','muted','Rimosso il '+formatDate(row.archived_at)));
   if(row.blocked)a.append(element('p','muted','Ripristina prima lo spot o il post collegato.'));
   const b=action(removed?'Ripristina':'Sposta nel cestino',()=>change(row),removed?'approve':'reject');b.disabled=row.blocked;a.append(b);host.append(a);
  }
 }
 async function load(){
  const id=++seq;
  host.textContent='Caricamento…';
  try{const data=await q(db.rpc('uf_admin_catalog'));if(id!==seq)return;rows=data;draw()}
  catch(e){if(id===seq){rows=[];host.textContent='Elenco non disponibile. Riprova con Aggiorna.'}throw e}
 }
 function reset(){page=0;draw()}
 search.oninput=reset;filter.onchange=reset;
 $('archive-prev').onclick=()=>{page--;draw();search.scrollIntoView({block:'center'})};
 $('archive-next').onclick=()=>{page++;draw();search.scrollIntoView({block:'center'})};
 for(const b of document.querySelectorAll('[data-archive]'))b.onclick=()=>{
  removed=b.dataset.archive==='trash';
  document.querySelectorAll('[data-archive]').forEach(x=>{x.classList.toggle('selected',x===b);x.setAttribute('aria-pressed',String(x===b))});
  search.value='';filter.value='';reset();
 };
 document.querySelector('[data-tab="published"]').addEventListener('click',run(load));
 $('refresh').addEventListener('click',run(async()=>{if(!$('tab-published').hidden)await load()}));
})();