begin;
create or replace function public.cb_execute_check(p_request_id uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare r public.check_requests%rowtype; s public.sessions%rowtype; c public.session_characters%rowtype; a integer[]; v integer; m integer; t bigint; o text; rid uuid;
begin
 select * into r from public.check_requests where id=p_request_id;
 select * into s from public.sessions where id=r.session_id for update;
 if auth.uid() is null or s.id is null or s.status='closed' or not public.is_session_member(s.id) then raise exception 'Session unavailable'; end if;
 select * into r from public.check_requests where id=p_request_id for update;
 if r.target_id is distinct from auth.uid() or r.status is distinct from 'approved' then raise exception 'Request unavailable'; end if;
 select * into c from public.session_characters where id=r.character_id and session_id=s.id and user_id=auth.uid() and is_active for share;
 if not found then raise exception 'Character inactive'; end if;
 m:=floor(((c.sins->>r.stat)::numeric-10)/2)::integer;
 select array_agg(floor(random()*20)::integer+1) into a from generate_series(1,case when r.mode='normal' then 1 else 2 end);
 v:=case when r.mode='adv' then greatest(a[1],a[2]) when r.mode='dis' then least(a[1],a[2]) else a[1] end;
 t:=v::bigint+m+r.extra;
 o:=case when v=20 then 'critical_success' when v=1 then 'critical_failure' when t>=r.dc then 'success' else 'failure' end;
 insert into public.dice_rolls(session_id,user_id,request_id,sides,rolls,chosen,stat_modifier,extra,total,outcome) values(s.id,auth.uid(),r.id,20,a,v,m,r.extra,t,o) returning id into rid;
 update public.check_requests set status='completed' where id=r.id;
 return rid;
end; $$;
commit;
