do $test$
declare r uuid; a uuid; sid uuid; req uuid:=gen_random_uuid(); data jsonb:='{"name":"Parco test","category":"Bike Park","latitude":42,"longitude":12,"city":"Test","region":"Test","province":"Test","legal_access":true}'; ph text[]:=array[encode(decode('ffd8ff'||repeat('00',20)||'ffd9','hex'),'base64')];
begin
 if uf_v6_private.valid_payload('spot',data,ph) is not true or uf_v6_private.valid_payload('spot',data||'{"category":"Drop"}'::jsonb,ph) is not true or uf_v6_private.valid_payload('spot',data||'{"category":"Invalid"}'::jsonb,ph) is not false then raise exception 'category'; end if;
 select id into strict r from public.riders where active and role='rider' limit 1;
 select id into strict a from public.riders where active and role='admin' limit 1;
 begin
 perform set_config('request.jwt.claim.sub',r::text,true);
 sid:=public.v6_submit(req,'spot',data,ph);
 if (public.v6_public_content()->'spots') @> jsonb_build_array(jsonb_build_object('id',sid)) then raise exception 'pending';end if;
 perform set_config('request.jwt.claim.sub',a::text,true);
 perform public.v6_decide(sid,'approved','test');
 if not ((public.v6_public_content()->'spots') @> jsonb_build_array(jsonb_build_object('id',sid,'category','Bike Park'))) then raise exception 'approved';end if;
 perform public.uf_admin_archive('v6_spot',sid,false,'test');
 if (public.v6_public_content()->'spots') @> jsonb_build_array(jsonb_build_object('id',sid)) then raise exception 'archive';end if;
 perform public.uf_admin_archive('v6_spot',sid,true,'test');
 raise exception using errcode='Z6013',message='rollback';
 exception when sqlstate 'Z6013' then null;
 end;
 if exists(select from uf_v6_private.submissions where request_id=req) then raise exception 'residue';end if;
end $test$;