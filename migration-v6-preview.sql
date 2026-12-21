-- STAGING ONLY. Review and test before production. Existing records are not overwritten.
begin;
create schema if not exists uf_v6_private;
revoke all on schema uf_v6_private from public,anon,authenticated;
create table uf_v6_private.submissions (
 id uuid primary key default gen_random_uuid(),
 request_id uuid not null unique,
 owner_id uuid, -- opaque auth ID; not exposed publicly
 kind text not null check(kind in ('spot','trail','report')),
 payload jsonb not null,
 photos text[] not null default '{}',
 status text not null default 'pending' check(status in ('pending','approved','rejected','withdrawn')),
 created_at timestamptz not null default now(),
 batch_id uuid, external_id text unique, published_id uuid
);
alter table uf_v6_private.submissions enable row level security;
create index v6_owner_created_idx on uf_v6_private.submissions(owner_id,created_at desc);
create index v6_queue_status_idx on uf_v6_private.submissions(status,created_at);
create table uf_v6_private.trails (
 id uuid primary key default gen_random_uuid(),
 submission_id uuid unique not null references uf_v6_private.submissions(id),
 data jsonb not null,
 active boolean not null default true
);
alter table uf_v6_private.trails enable row level security;
create table uf_v6_private.saved (
 rider_id uuid not null references public.riders(id), trail_id uuid not null references uf_v6_private.trails(id), primary key(rider_id,trail_id)
);
alter table uf_v6_private.saved enable row level security;
create table uf_v6_private.ranking_preferences (rider_id uuid primary key references public.riders(id), enabled boolean not null default false);
alter table uf_v6_private.ranking_preferences enable row level security;
create table uf_v6_private.photo_data (
 id uuid primary key default gen_random_uuid(),
 media_id uuid unique not null references public.media(id) on delete cascade,
 data text not null
);
alter table uf_v6_private.photo_data enable row level security;
-- Guests have no rider profile. NULL author is deliberate, not an impersonation.
alter table public.spots alter column author_id drop not null;
alter table public.media alter column author_id drop not null;

create function uf_v6_private.valid_geometry(g jsonb) returns boolean language plpgsql immutable set search_path='' as $$
declare s jsonb; p jsonb; n int:=0; e double precision;
begin
 if jsonb_typeof(g) is distinct from 'array' or jsonb_array_length(g) not between 1 and 500 then return false; end if;
 for s in select value from jsonb_array_elements(g) loop
  if jsonb_typeof(s) is distinct from 'array' or jsonb_array_length(s)<2 then return false; end if;
  for p in select value from jsonb_array_elements(s) loop
   n:=n+1; if n>20000 or jsonb_typeof(p) is distinct from 'array' or jsonb_array_length(p)<>3 then return false; end if;
   if jsonb_typeof(p->0) is distinct from 'number' or jsonb_typeof(p->1) is distinct from 'number'
    or (p->>0)::double precision not between -90 and 90 or (p->>1)::double precision not between -180 and 180 then return false; end if;
   if p->2 <> 'null'::jsonb then
    if jsonb_typeof(p->2) is distinct from 'number' then return false; end if;
    e:=(p->>2)::double precision; if e not between -500 and 10000 then return false; end if;
   end if;
  end loop;
 end loop;
 return true;
exception when others then return false;
end $$;

create function uf_v6_private.valid_payload(k text,p jsonb,ph text[]) returns boolean language plpgsql immutable set search_path='' as $$
declare a text; b bytea;
begin
 if p is null or jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>1800000 or ph is null then return false; end if;
 if k='report' then return coalesce(length(trim(p->>'reason')),0) between 1 and 500 and p->>'target_type' in ('trail','spot') and p->>'target' ~ '^[0-9a-f-]{36}$' and cardinality(ph)=0; end if;
 if coalesce(length(trim(p->>'name')),0) not between 1 and 120 or coalesce(length(p->>'description'),0)>2000 or coalesce(p->>'difficulty','') not in ('','Facile','Media','Difficile','Esperto') or p->'legal_access' is distinct from 'true'::jsonb then return false; end if;
 if k='trail' then return p->>'category' in ('Single track','Downhill','Freeride','Discesa') and uf_v6_private.valid_geometry(p->'segments') and cardinality(ph)=0; end if;
 if k<>'spot' or p->>'category' not in ('Scalinata','Drop','Percorso','Salto','Ostacolo') or p->>'category' is null
 or coalesce(length(trim(p->>'city')),0) not between 1 and 100 or coalesce(length(trim(p->>'province')),0) not between 1 and 100 or coalesce(length(trim(p->>'region')),0) not between 1 and 100
 or jsonb_typeof(p->'latitude') is distinct from 'number' or jsonb_typeof(p->'longitude') is distinct from 'number' or (p->>'latitude')::double precision not between -90 and 90 or (p->>'longitude')::double precision not between -180 and 180
 or cardinality(ph) not between 1 and 4 or (select count(distinct x) from unnest(ph) x)<>cardinality(ph) then return false; end if;
 foreach a in array ph loop
  if a is null or length(a)>1000000 or a !~ '^[A-Za-z0-9+/]+={0,2}$' then return false; end if;
  b:=decode(a,'base64');
  -- Bounded MIME signature only. Full server-side image decode/re-encode is a RELEASE BLOCKER.
  if octet_length(b)<20 or substring(b from 1 for 3)<>decode('ffd8ff','hex') or substring(b from octet_length(b)-1 for 2)<>decode('ffd9','hex') then return false; end if;
 end loop;
 return true;
exception when others then return false;
end $$;

-- Existing read permissions continue unchanged. Public reads return a whitelist, not author UUIDs.
create function public.v6_public_content() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'spots',coalesce((select jsonb_agg(to_jsonb(s) order by s.created_at desc) from (select id,name,description,category,city,province,region,latitude,longitude,difficulty,status,created_at from public.spots where status='approved' order by created_at desc limit 5000) s),'[]'::jsonb),
 'media',coalesce((select jsonb_agg(to_jsonb(m) order by m.created_at desc) from (select m.id,m.spot_id,m.media_type,m.media_url,m.caption,m.status,m.created_at,m.initial_spot_photo from public.media m where m.status='approved' and m.media_type='photo' and (m.spot_id is null or exists(select 1 from public.spots s where s.id=m.spot_id and s.status='approved')) order by m.created_at desc limit 5000) m),'[]'::jsonb));
$$;
-- Make only approved photo objects eligible for temporary signed URLs.
create function public.v6_public_photo_allowed(path text) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.media m where m.media_url=path and m.media_type='photo' and m.status='approved' and m.author_id::text=split_part(path,'/',1) and (m.spot_id is null or exists(select 1 from public.spots s where s.id=m.spot_id and s.status='approved')));
$$;
create policy v6_approved_photo_read on storage.objects for select to anon,authenticated using(bucket_id='rider-photos' and public.v6_public_photo_allowed(name));

create function public.v6_submit(request_id uuid,kind text,payload jsonb,photos text[]) returns uuid language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); sid uuid; clean jsonb; k text:=kind; old uf_v6_private.submissions%rowtype;
begin
 if uid is null or not (coalesce((auth.jwt()->>'is_anonymous')::boolean,false) or public.is_active_rider()) then raise exception 'Sessione non autorizzata'; end if;
 if request_id is null or uf_v6_private.valid_payload(k,payload,photos) is not true then raise exception 'Proposta non valida'; end if;
 -- Serialize writes per identity. Enforce quotas even if client code is bypassed.
 perform pg_advisory_xact_lock(hashtextextended(uid::text,6));
 select * into old from uf_v6_private.submissions s where s.request_id=v6_submit.request_id;
 if found then
  if old.owner_id=uid and old.kind=k then return old.id; end if;
  raise exception 'Identificativo già utilizzato';
 end if;
 if (select count(*) from uf_v6_private.submissions s where s.owner_id=uid and s.created_at>now()-interval '1 day')>=10 or exists(select 1 from uf_v6_private.submissions s where s.owner_id=uid and s.created_at>now()-interval '15 seconds') then raise exception 'Limite invii raggiunto. Riprova più tardi.'; end if;
 if k='spot' then clean:=jsonb_build_object('name',trim(payload->>'name'),'description',coalesce(payload->>'description',''),'category',payload->>'category','city',payload->>'city','province',payload->>'province','region',payload->>'region','difficulty',coalesce(payload->>'difficulty',''),'latitude',payload->'latitude','longitude',payload->'longitude','legal_access',true);
 elsif k='trail' then clean:=jsonb_build_object('name',trim(payload->>'name'),'category',payload->>'category','difficulty',coalesce(payload->>'difficulty',''),'segments',payload->'segments','source','Community','legal_access',true);
 else
  if payload->>'target_type'='trail' and not exists(select 1 from uf_v6_private.trails t where t.id=(payload->>'target')::uuid and t.active) then raise exception 'Percorso non disponibile'; end if;
  if payload->>'target_type'='spot' and not exists(select 1 from public.spots s where s.id=(payload->>'target')::uuid and s.status='approved') then raise exception 'Spot non disponibile'; end if;
  clean:=jsonb_build_object('reason',trim(payload->>'reason'),'target',payload->>'target','target_type',payload->>'target_type');
 end if;
 if exists(select 1 from uf_v6_private.submissions s where s.owner_id=uid and s.kind=k and s.payload=clean and s.photos= v6_submit.photos and s.status in ('pending','approved')) then raise exception 'Proposta già inviata'; end if;
 insert into uf_v6_private.submissions(request_id,owner_id,kind,payload,photos) values(v6_submit.request_id,uid,k,clean,v6_submit.photos) returning id into sid;
 return sid;
end $$;

create function public.v6_review_queue() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_admin() then raise exception 'Non autorizzato'; end if;
 return coalesce((select jsonb_agg(to_jsonb(s) order by s.created_at) from (select id,kind,payload,photos,created_at,batch_id from uf_v6_private.submissions where status='pending' order by created_at limit 30) s),'[]'::jsonb);
end $$;

create function public.v6_decide(target uuid,decision text,why text,corrected_name text default '') returns void language plpgsql security definer set search_path='' as $$
declare r uf_v6_private.submissions%rowtype; p jsonb; sid uuid; mid uuid; pid uuid; a text; rid uuid;
begin
 if not public.is_admin() or decision not in ('approved','rejected') or coalesce(length(trim(why)),0) not between 1 and 1000 or coalesce(length(corrected_name),0)>120 then raise exception 'Decisione non autorizzata o non valida'; end if;
 select * into r from uf_v6_private.submissions where id=target and status='pending' for update;
 if not found then raise exception 'Proposta non in attesa'; end if;
 p:=r.payload;
 if trim(coalesce(corrected_name,''))<>'' and r.kind<>'report' then p:=jsonb_set(p,'{name}',to_jsonb(trim(corrected_name))); end if;
 select id into rid from public.riders where id=r.owner_id and active;
 if decision='approved' and r.kind='spot' then
  insert into public.spots(author_id,name,description,category,city,province,region,latitude,longitude,difficulty,status) values(rid,p->>'name',p->>'description',p->>'category',p->>'city',p->>'province',p->>'region',(p->>'latitude')::double precision,(p->>'longitude')::double precision,nullif(p->>'difficulty',''),'approved') returning id into sid;
  foreach a in array r.photos loop
   pid:=gen_random_uuid();
   insert into public.media(author_id,spot_id,media_type,media_url,caption,status,initial_spot_photo) values(rid,sid,'photo','v6:'||pid,p->>'name','approved',true) returning id into mid;
   insert into uf_v6_private.photo_data(id,media_id,data) values(pid,mid,a);
  end loop;
 elsif decision='approved' and r.kind='trail' then
  insert into uf_v6_private.trails(submission_id,data) values(r.id,p) returning id into sid;
 elsif decision='approved' and r.kind='report' then
  -- Approval records a report as reviewed. It does NOT silently delete community content.
  null;
 end if;
 update uf_v6_private.submissions set status=decision,payload=p,published_id=sid,photos='{}' where id=r.id;
 insert into public.moderation_log(moderator_id,content_type,content_id,decision,reason) values(auth.uid(),'v6_'||r.kind,r.id,decision,trim(why));
end $$;

create function public.v6_photo(target uuid) returns text language sql stable security definer set search_path='' as $$
 select d.data from uf_v6_private.photo_data d join public.media m on m.id=d.media_id where d.id=target and m.status='approved' and exists(select 1 from public.spots s where s.id=m.spot_id and s.status='approved');
$$;
create function public.v6_trails() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(t.data||jsonb_build_object('id',t.id)),'[]'::jsonb) from (select id,data from uf_v6_private.trails where active limit 5000) t;
$$;
create function public.v6_import_osm(batch uuid,payload jsonb) returns boolean language plpgsql security definer set search_path='' as $$
declare ext text; p jsonb; n int;
begin
 if not public.is_admin() or batch is null then raise exception 'Non autorizzato'; end if;
 if payload->>'source'<>'OpenStreetMap' or payload->>'license'<>'ODbL-1.0' or coalesce(payload->>'external_id','') !~ '^way/[0-9]+$'
 or coalesce(payload->'tags'->>'mtb:scale','')='' or coalesce(payload->'tags'->>'access','') in ('private','no','customers','permit') or coalesce(payload->'tags'->>'bicycle','') in ('private','no','customers','permit') or coalesce(length(payload->>'name'),0) not between 1 and 120 or uf_v6_private.valid_geometry(payload->'segments') is not true or octet_length(payload::text)>1800000 then raise exception 'Estratto OSM non valido'; end if;
 ext:='osm:'||(payload->>'external_id');
 p:=jsonb_build_object('name',payload->>'name','category','Single track','difficulty','','segments',payload->'segments','source','OpenStreetMap','external_id',payload->>'external_id','license','ODbL-1.0','tags',payload->'tags','source_version',payload->'source_version','imported_at',now(),'area','Viterbo - da verificare');
 if exists(select 1 from uf_v6_private.submissions s where s.kind='trail' and s.status in ('pending','approved') and s.payload->'segments'=p->'segments') then return false; end if;
 insert into uf_v6_private.submissions(request_id,owner_id,kind,payload,batch_id,external_id) values(gen_random_uuid(),auth.uid(),'trail',p,batch,ext)
 on conflict(external_id) do nothing;
 get diagnostics n=row_count;return n=1;
end $$;
create function public.v6_rollback_batch(batch uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_admin() or batch is null then raise exception 'Non autorizzato'; end if;
 update uf_v6_private.trails t set active=false where exists(select 1 from uf_v6_private.submissions s where s.id=t.submission_id and s.batch_id=batch and s.external_id like 'osm:%');
 update uf_v6_private.submissions s set status='withdrawn' where s.batch_id=batch and s.external_id like 'osm:%' and s.status in ('pending','approved');
 insert into public.moderation_log(moderator_id,content_type,content_id,decision,reason) values(auth.uid(),'v6_osm_batch',batch,'withdrawn','Annullamento lotto OSM');
end $$;
create function public.v6_save_trail(target uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_active_rider() or not exists(select 1 from uf_v6_private.trails t where t.id=target and t.active) then raise exception 'Non autorizzato'; end if;
 insert into uf_v6_private.saved(rider_id,trail_id) values(auth.uid(),target) on conflict do nothing;
end $$;
create function public.v6_personal() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not public.is_active_rider() then raise exception 'Non autorizzato'; end if;
 return jsonb_build_object('ranking_opt',coalesce((select enabled from uf_v6_private.ranking_preferences where rider_id=auth.uid()),false),'proposals',coalesce((select jsonb_agg(jsonb_build_object('name',coalesce(s.payload->>'name',s.kind),'status',s.status)) from uf_v6_private.submissions s where s.owner_id=auth.uid()),'[]'::jsonb),'saved',coalesce((select jsonb_agg(t.data||jsonb_build_object('id',t.id)) from uf_v6_private.saved s join uf_v6_private.trails t on t.id=s.trail_id where s.rider_id=auth.uid() and t.active),'[]'::jsonb));
end $$;

create function public.v6_set_ranking(enabled boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 if not public.is_active_rider() or enabled is null then raise exception 'Non autorizzato'; end if;
 insert into uf_v6_private.ranking_preferences(rider_id,enabled) values(auth.uid(),enabled) on conflict(rider_id) do update set enabled=excluded.enabled;
end $$;
create function public.v6_ranking(scope text,territory text,monthly boolean) returns table(nickname text,flags bigint) language sql stable security definer set search_path='' as $$
 select r.nickname,count(*) from public.conquests c join public.riders r on r.id=c.rider_id join public.spots s on s.id=c.spot_id join uf_v6_private.ranking_preferences p on p.rider_id=r.id and p.enabled where public.is_active_rider() and r.active and s.status='approved' and (not monthly or c.conquered_at>=date_trunc('month',now())) and (scope='national' or scope='province' and lower(s.province)=lower(territory) or scope='city' and lower(s.city)=lower(territory) or scope='region' and lower(s.region)=lower(territory)) group by r.id,r.nickname order by count(*) desc,r.nickname;
$$;
revoke all on function public.v6_set_ranking(boolean),public.v6_ranking(text,text,boolean) from public,anon,authenticated;
grant execute on function public.v6_set_ranking(boolean),public.v6_ranking(text,text,boolean) to authenticated;
revoke all on function public.v6_public_content(),public.v6_public_photo_allowed(text),public.v6_submit(uuid,text,jsonb,text[]),public.v6_review_queue(),public.v6_decide(uuid,text,text,text),public.v6_photo(uuid),public.v6_trails(),public.v6_import_osm(uuid,jsonb),public.v6_rollback_batch(uuid),public.v6_save_trail(uuid),public.v6_personal() from public,anon,authenticated;
grant execute on function public.v6_public_content(),public.v6_public_photo_allowed(text),public.v6_photo(uuid),public.v6_trails() to anon,authenticated;
grant execute on function public.v6_submit(uuid,text,jsonb,text[]),public.v6_review_queue(),public.v6_decide(uuid,text,text,text),public.v6_import_osm(uuid,jsonb),public.v6_rollback_batch(uuid),public.v6_save_trail(uuid),public.v6_personal() to authenticated;
commit;
