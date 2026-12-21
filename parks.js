'use strict';
function parkMatches(s,layer){
 return layer==='all'||(layer==='park'&&s.category==='Bike Park')||(layer==='urban'&&s.category!=='Bike Park');
}
function parkUrl(id){
 const url=new URL('./',location.href);
 url.searchParams.set('park',id);
 return url.href;
}
async function parkSend(data,feedback){
 try{
  if(navigator.share){await navigator.share(data);return;}
  const value=data.url||data.text;
  await navigator.clipboard.writeText(value);
  feedback(data.url?'Link copiato.':'Messaggio copiato. Incollalo nella chat di chi ti ha invitato.');
 }catch(e){if(e.name!=='AbortError')window.prompt('Copia e condividi',data.url||data.text)}
}
function parkShare(s){
 return action('Condividi Bike Park',()=>parkSend({title:'Urban Freeride',text:'Scopri il Bike Park su Urban Freeride. Se non hai un account, rispondimi per chiedere un invito.',url:parkUrl(s.id)},msg));
}
const parkId=new URLSearchParams(location.search).get('park');
let parkOpened=false;
if(/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(parkId||'')){
 $('park-invite').hidden=false;
 $('park-request').onclick=()=>parkSend({text:'Ciao! Ho visto il link del Bike Park e vorrei un invito a Urban Freeride. '+parkUrl(parkId)},t=>$('park-info').textContent=t);
}
function openLinkedPark(){
 if(parkOpened||!parkId||$('park-invite').hidden)return;
 parkOpened=true;
 const park=approvedSpots().find(s=>s.id===parkId&&s.category==='Bike Park');
 if(!park)return msg('Questo Bike Park non è più disponibile.');
 $('v6-layer').value='park';$('explore-province').value='';updateCityOptions('');
 renderExplore();renderTrails();go('screen-map');
 setTimeout(()=>{if(map&&$('screen-map').classList.contains('active')){
 map.setView([park.latitude,park.longitude],16);mapMarkerById.get(park.id)?.openPopup();
 }},200);
}
const parkForm=$('spot-form');
function parkTitle(){
 const active=parkForm.elements.c.value==='Bike Park';
 parkForm.querySelector('h2').textContent=active?'Nuovo Bike Park':'Nuovo spot con foto';
 parkForm.elements.n.placeholder=active?'Nome del Bike Park':'Nome dello spot';
 parkForm.elements.d.placeholder=active?'Piste, servizi e condizioni di accesso':'Accesso consentito, caratteristiche e rischi';
 for(const id of ['v6-urban','park-add','v6-trail'])$(id).setAttribute('aria-pressed',String(id===(parkForm.hidden?'v6-trail':active?'park-add':'v6-urban')));
}
parkForm.elements.c.onchange=parkTitle;
$('park-add').onclick=()=>{
 $('v6-urban').click();parkForm.elements.c.value='Bike Park';parkTitle();
};
for(const id of ['v6-urban','v6-trail'])$(id).addEventListener('click',()=>queueMicrotask(parkTitle));
parkTitle();