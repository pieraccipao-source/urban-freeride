-- Test transazionale. Le proposte sintetiche sono annullate anche in caso di esito positivo.
do $test$
declare tester uuid; moderator uuid; sid uuid; tid uuid; req uuid:=gen_random_uuid(); lot uuid:=gen_random_uuid(); denied boolean:=false;
trail jsonb:='{"name":"TEST V6","category":"Discesa","legal_access":true,"segments":[[[42,12,null],[42.01,12.01,null]]]}';
osm jsonb:='{"source":"OpenStreetMap","license":"ODbL-1.0","external_id":"way/99999999999999","tags":{"mtb:scale":"1"},"name":"TEST OSM","segments":[[[42,12,null],[42.02,12.02,null]]]}';
begin
select id into strict tester from public.riders where role='rider' and active limit 1;
select id into strict moderator from public.riders where role='admin' and active limit 1;
if has_function_privilege('anon','public.v6_submit(uuid,text,jsonb,text[])','execute') or has_schema_privilege('authenticated','uf_v6_private','usage') then raise exception 'grant'; end if;
begin
 perform set_config('request.jwt.claim.sub',tester::text,true);
 if uf_v6_private.valid_geometry('[[[91,1,null],[1,1,null]]]') then raise exception 'geometry'; end if;
 begin perform public.v6_review_queue(); exception when raise_exception then denied:=sqlerrm='Non autorizzato'; end;
 if not denied then raise exception 'admin guard'; end if;
 sid:=public.v6_submit(req,'trail',trail,'{}');
 if public.v6_submit(req,'trail',trail,'{}')<>sid then raise exception 'retry'; end if;
 if exists(select from uf_v6_private.trails where submission_id=sid) then raise exception 'pending'; end if;
 perform public.v6_set_ranking(true);
 if public.v6_personal()->>'ranking_opt' is distinct from 'true' then raise exception 'privacy'; end if;
 perform set_config('request.jwt.claim.sub',moderator::text,true);
 perform public.v6_review_queue();
 perform public.v6_decide(sid,'approved','TEST');
 select id into strict tid from uf_v6_private.trails where submission_id=sid;
 perform public.v6_save_trail(tid);
 if not public.v6_import_osm(lot,osm) or public.v6_import_osm(lot,osm) then raise exception 'import'; end if;
 select id into strict sid from uf_v6_private.submissions where batch_id=lot;
 perform public.v6_decide(sid,'approved','TEST');
 perform public.v6_rollback_batch(lot);
 if exists(select from uf_v6_private.trails where submission_id=sid and active) or not exists(select from uf_v6_private.trails where id=tid and active) then raise exception 'rollback'; end if;
 perform public.v6_public_content(); perform public.v6_trails();
 raise exception using errcode='Z6001', message='rollback test';
exception when sqlstate 'Z6001' then null;
end;
if exists(select from uf_v6_private.submissions where request_id=req or batch_id=lot) then raise exception 'residue'; end if;
end $test$;
