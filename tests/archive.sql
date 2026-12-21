do $test$
declare a uuid; r uuid; s uuid; m uuid; c uuid; v uuid; p uuid; t uuid; k text; idtest uuid; denied boolean:=false;
begin
 select id into strict a from public.riders where active and role='admin' limit 1;
 select id into strict r from public.riders where active and role='rider' limit 1;
 if has_function_privilege('anon','public.uf_admin_catalog()','execute') then raise exception 'anon';end if;
 begin
 perform set_config('request.jwt.claim.sub',r::text,true);
 begin perform public.uf_admin_archive('spots',gen_random_uuid(),false,'test');exception when raise_exception then denied:=sqlerrm='Non autorizzato o motivo mancante';end;
 if not denied then raise exception 'guard';end if;
 perform set_config('request.jwt.claim.sub',a::text,true);
 insert into public.spots(author_id,name,category,city,province,region,latitude,longitude,status) values(r,'test','Drop','test','test','test',42,12,'approved') returning id into s;
 insert into public.media(author_id,spot_id,media_type,media_url,status) values(r,s,'photo','test','approved') returning id into m;
 insert into public.comments(author_id,media_id,content,status) values(r,m,'test','approved') returning id into c;
 insert into uf_v6_private.submissions(request_id,kind,payload,status) values(gen_random_uuid(),'spot','{"name":"test"}','approved') returning id into v;
 insert into uf_v6_private.photo_data(spot_id,data) values(v,'test') returning id into p;
 insert into uf_v6_private.submissions(request_id,kind,payload,status) values(gen_random_uuid(),'trail','{"name":"test"}','approved') returning id into t;
 insert into uf_v6_private.trails(submission_id,data) values(t,'{}');
 for k,idtest in select * from (values('media',m),('spots',s),('comments',c),('v6_photo',p),('v6_spot',v),('v6_trail',t)) z loop
 perform public.uf_admin_archive(k,idtest,false,'test');
 if not exists(select 1 from jsonb_array_elements(public.uf_admin_catalog()) j where j->>'id'=idtest::text and j->>'archived_at' is not null) then raise exception 'archive %',k;end if;
 if k in ('v6_photo','v6_spot') then
 perform set_config('request.jwt.claim.sub',r::text,true);
 if public.v6_photo(p) is not null then raise exception 'visible';end if;
 perform set_config('request.jwt.claim.sub',a::text,true); end if;
 perform public.uf_admin_archive(k,idtest,true,'test');
 if not exists(select 1 from jsonb_array_elements(public.uf_admin_catalog()) j where j->>'id'=idtest::text and j->>'archived_at' is null) then raise exception 'restore %',k;end if;
 end loop;
 raise exception using errcode='Z6002',message='rollback';
 exception when sqlstate 'Z6002' then null;
 end;
 if exists(select from public.spots where id=s) then raise exception 'test residue';end if;
end $test$;