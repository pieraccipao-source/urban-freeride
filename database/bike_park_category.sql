do $migration$
declare src text:=pg_get_functiondef('uf_v6_private.valid_payload(text,jsonb,text[])'::regprocedure);
begin
 if position($old$'Salto','Ostacolo')$old$ in src)=0 then raise exception 'Validatore cambiato'; end if;
 execute replace(src,$old$'Salto','Ostacolo')$old$,$new$'Salto','Ostacolo','Bike Park')$new$);
end $migration$;