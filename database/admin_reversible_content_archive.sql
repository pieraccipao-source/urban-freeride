-- Reversible removal of approved community items. No media or account deletion.
set local lock_timeout='3s';
alter table public.spots add column archived_at timestamptz;
alter table public.media add column archived_at timestamptz;
alter table public.comments add column archived_at timestamptz;
alter table uf_v6_private.submissions add column archived_at timestamptz;
alter table uf_v6_private.photo_data add column archived_at timestamptz;

alter table public.media add constraint uf_archive_media_check check(archived_at is null or status='rejected');
alter table public.comments add constraint uf_archive_comments_check check(archived_at is null or status='rejected');
create policy archive_comments on public.comments as restrictive for select to authenticated using (
 public.is_admin() or (archived_at is null
 and (spot_id is null or exists(select 1 from public.spots s where s.id=comments.spot_id and s.archived_at is null))
 and (media_id is null or exists(select 1 from public.media m where m.id=comments.media_id and m.archived_at is null))));
create policy archive_spots on public.spots as restrictive for select to authenticated using (archived_at is null or public.is_admin());
create policy archive_media on public.media as restrictive for select to authenticated using (
 public.is_admin() or (archived_at is null and (spot_id is null or exists(select 1 from public.spots s where s.id=media.spot_id and s.archived_at is null))));
CREATE OR REPLACE FUNCTION public.v6_photo(target uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select d.data from uf_v6_private.photo_data d join uf_v6_private.submissions s on s.id=d.spot_id where (d.archived_at is null or public.is_admin()) and d.id=target and (s.status='approved' or (public.is_admin() and s.archived_at is not null)) and public.is_active_rider();
$function$
;
CREATE OR REPLACE FUNCTION public.v6_public_content()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 with approved as (select id,payload,created_at from uf_v6_private.submissions where kind='spot' and status='approved' and public.is_active_rider())
 select jsonb_build_object('spots',coalesce((select jsonb_agg(payload||jsonb_build_object('id',id,'v6',true,'status','approved') order by created_at desc) from approved),'[]'::jsonb),
 'media',coalesce((select jsonb_agg(jsonb_build_object('id',d.id,'spot_id',d.spot_id,'media_type','photo','media_url','v6:'||d.id,'v6',true,'status','approved','initial_spot_photo',true)) from uf_v6_private.photo_data d join approved a on a.id=d.spot_id where d.archived_at is null),'[]'::jsonb));
$function$
;
create function public.uf_admin_catalog() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if public.is_admin() is not true then raise exception 'Non autorizzato'; end if;
 return (select coalesce(jsonb_agg(to_jsonb(x) order by coalesce(x.archived_at,x.created_at) desc),'[]'::jsonb) from (
 select 'spots' as kind,s.id,s.name as title,concat_ws(' · ',s.category,s.city) as detail,s.created_at,s.archived_at,null::text as photo,false as blocked
 from public.spots s where s.status='approved' or s.archived_at is not null
 union all
 select 'media',m.id,coalesce(nullif(m.caption,''),s.name,'Post'),concat_ws(' · ',case when m.media_type='photo' then 'Foto' else 'Video' end,s.name),m.created_at,m.archived_at,case when m.media_type='photo' then m.media_url end,coalesce(s.status<>'approved',false)
 from public.media m left join public.spots s on s.id=m.spot_id where m.status='approved' or m.archived_at is not null
 union all
 select 'comments',c.id,c.content,coalesce(m.caption,s.name,'Commento'),c.created_at,c.archived_at,null,coalesce(m.status<>'approved',false) or coalesce(s.status<>'approved',false)
 from public.comments c left join public.media m on m.id=c.media_id left join public.spots s on s.id=coalesce(c.spot_id,m.spot_id) where c.status='approved' or c.archived_at is not null
 union all
 select 'v6_'||s.kind,s.id,s.payload->>'name',concat_ws(' · ',s.payload->>'category',s.payload->>'city',s.payload->>'source'),s.created_at,s.archived_at,null,false
 from uf_v6_private.submissions s where s.kind in ('spot','trail') and (s.status='approved' or (s.kind='spot' and s.archived_at is not null))
 union all
 select 'v6_photo',d.id,s.payload->>'name','Foto dello spot',s.created_at,d.archived_at,'v6:'||d.id,s.status<>'approved'
 from uf_v6_private.photo_data d join uf_v6_private.submissions s on s.id=d.spot_id where s.status='approved' or s.archived_at is not null
 ) x);
end $$;
create function public.uf_admin_archive(item_kind text,item_id uuid,restore boolean,reason text) returns void language plpgsql security definer set search_path='' as $$
declare stamp timestamptz; prev text; next_status text; changed integer; label text;
begin
 if public.is_admin() is not true or restore is null or coalesce(length(trim(reason)),0) not between 1 and 300 then raise exception 'Non autorizzato o motivo mancante'; end if;
 stamp:=case when not restore then now() end;
 prev:=case when restore then 'rejected' else 'approved' end;
 next_status:=case when restore then 'approved' else 'rejected' end;
 if item_kind in ('spots','media','comments') then
  execute format('update public.%I set archived_at=$1,status=$2 where id=$3 and status=$4 and (archived_at is not null)=$5',item_kind) using stamp,next_status,item_id,prev,restore;
 elsif item_kind='v6_spot' then
  update uf_v6_private.submissions set archived_at=stamp,status=case when restore then 'approved' else 'withdrawn' end where id=item_id and kind='spot' and status=case when restore then 'withdrawn' else 'approved' end and (archived_at is not null)=restore;
 elsif item_kind='v6_photo' then
  update uf_v6_private.photo_data set archived_at=stamp where id=item_id and (archived_at is not null)=restore;
 elsif item_kind='v6_trail' then
  update uf_v6_private.submissions set archived_at=stamp where id=item_id and kind='trail' and status='approved' and (archived_at is not null)=restore;
  if not found then raise exception 'Percorso non disponibile'; end if;
  update uf_v6_private.trails set active=restore where submission_id=item_id and active<>restore;
 else raise exception 'Tipo non valido'; end if;
 get diagnostics changed=row_count;
 if changed<>1 then raise exception 'Contenuto già modificato o non disponibile. Aggiorna la lista.'; end if;
 label:=case when restore then 'restored' else 'archived' end;
 insert into public.moderation_log(moderator_id,content_type,content_id,decision,reason) values(auth.uid(),item_kind,item_id,label,trim(reason));
end $$;
revoke all on function public.uf_admin_catalog(),public.uf_admin_archive(text,uuid,boolean,text) from public,anon,authenticated;
grant execute on function public.uf_admin_catalog(),public.uf_admin_archive(text,uuid,boolean,text) to authenticated;
