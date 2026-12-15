begin;
set local lock_timeout = '5s';
do $$ begin
if exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relname in ('cb_catalog','cb_inventory','cb_developers','cb_item_effects','cb_equipment_requests')) then raise exception 'v0.0.5 objects already exist; stop'; end if;
if to_regprocedure('public.cb_execute_check(uuid)') is null then raise exception 'v0.0.4 missing'; end if;
end $$;
-- catalog.sql

create table public.cb_developers(user_id uuid primary key references auth.users(id) on delete cascade);
alter table public.cb_developers enable row level security;
revoke all on public.cb_developers from public,anon,authenticated;
create function public.cb_is_developer() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.cb_developers where user_id=auth.uid()) $$;
revoke all on function public.cb_is_developer() from public,anon;
grant execute on function public.cb_is_developer() to authenticated;
create table public.cb_catalog(id uuid primary key default gen_random_uuid(), owner_id uuid references auth.users(id), source_id uuid references public.cb_catalog(id), draft jsonb not null, published jsonb, version integer not null default 0, archived boolean not null default false, updated_at timestamptz not null default now(), check(jsonb_typeof(draft)='object'));
create table public.cb_catalog_history(id bigint generated always as identity primary key, item_id uuid not null references public.cb_catalog(id), version integer not null, snapshot jsonb not null, actor uuid not null references auth.users(id), created_at timestamptz not null default now(), unique(item_id,version));
alter table public.cb_catalog enable row level security;
alter table public.cb_catalog_history enable row level security;
revoke all on public.cb_catalog,public.cb_catalog_history from public,anon,authenticated;
-- Drafts and hidden abilities are never exposed through direct table reads.
create function public.cb_catalog_list(p_admin boolean default false) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Login required'; end if;
 if p_admin then
  if not public.cb_is_developer() then raise exception 'Developer required'; end if;
  return coalesce((select jsonb_agg(to_jsonb(c) order by updated_at desc) from public.cb_catalog c where owner_id is null),'[]'::jsonb);
 end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',id,'owner_id',owner_id,'source_id',source_id,'version',version,'draft',case when owner_id=auth.uid() then draft else published - 'hidden' - 'memo' end) order by updated_at desc) from public.cb_catalog where not archived and (owner_id=auth.uid() or (owner_id is null and published is not null))),'[]'::jsonb);
end $$;
create function public.cb_catalog_save(p_id uuid,p_data jsonb,p_official boolean default false) returns uuid language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); rid uuid;
begin
 if uid is null or p_official is null or (p_official and not public.cb_is_developer()) then raise exception 'Permission denied'; end if;
 if jsonb_typeof(p_data) is distinct from 'object' or coalesce(length(trim(p_data->>'name')),0) not between 1 and 120 or coalesce(p_data->>'category','') not in ('무기','방어구','장신구','소모품','재료','중요 아이템','기타') or octet_length(p_data::text)>100000 then raise exception 'Invalid item'; end if;
 if p_id is null then insert into public.cb_catalog(owner_id,draft) values(case when p_official then null else uid end,p_data) returning id into rid;
 else update public.cb_catalog set draft=p_data,updated_at=now() where id=p_id and not archived and ((p_official and owner_id is null) or (not p_official and owner_id=uid)) returning id into rid; end if;
 if rid is null then raise exception 'Item unavailable'; end if; return rid;
end $$;
create function public.cb_catalog_publish(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
declare c public.cb_catalog%rowtype;
begin
 if not public.cb_is_developer() then raise exception 'Developer required'; end if;
 update public.cb_catalog set published=draft,version=version+1,updated_at=now() where id=p_id and owner_id is null and not archived returning * into c;
 if not found then raise exception 'Item unavailable'; end if;
 insert into public.cb_catalog_history(item_id,version,snapshot,actor) values(c.id,c.version,c.published,auth.uid());
end $$;
create function public.cb_catalog_copy(p_id uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare rid uuid;
begin
 if auth.uid() is null then raise exception 'Login required'; end if;
 insert into public.cb_catalog(owner_id,source_id,draft,version) select auth.uid(),id,published-'hidden'-'memo',version from public.cb_catalog where id=p_id and owner_id is null and published is not null and not archived returning id into rid;
 if rid is null then raise exception 'Item unavailable'; end if; return rid;
end $$;
revoke all on function public.cb_catalog_list(boolean),public.cb_catalog_save(uuid,jsonb,boolean),public.cb_catalog_publish(uuid),public.cb_catalog_copy(uuid) from public,anon;
grant execute on function public.cb_catalog_list(boolean),public.cb_catalog_save(uuid,jsonb,boolean),public.cb_catalog_publish(uuid),public.cb_catalog_copy(uuid) to authenticated;
-- inventory.sql

-- Stage 2 foundation; run only after catalog.sql in a test database.
create table public.cb_inventory (
 id uuid primary key default gen_random_uuid(), pc_id uuid not null references public.session_characters(id) on delete cascade,
 catalog_id uuid references public.cb_catalog(id), snapshot jsonb not null,
 quantity bigint not null check(quantity>0), stack_limit bigint check(stack_limit>0),
 allowed_slots text[] not null default '{}', equipped_slots text[] not null default '{}',
 slot_count integer not null default 1 check(slot_count between 1 and 21),
 transfer_locked boolean not null default false, discard_locked boolean not null default false,
 check(stack_limit is null or quantity<=stack_limit), check(cardinality(equipped_slots)=0 or quantity=1)
);
create table public.cb_inventory_log(id bigint generated always as identity primary key, session_id uuid not null references public.sessions(id) on delete cascade, actor uuid not null, action text not null, item_id uuid, detail jsonb not null, created_at timestamptz not null default now());
alter table public.cb_inventory enable row level security;
alter table public.cb_inventory_log enable row level security;
revoke all on public.cb_inventory,public.cb_inventory_log from public,anon,authenticated;
create function public.cb_slots() returns text[] language sql immutable set search_path='' as $$ select array['머리','상의','하의','신발','손','눈1','눈2','머리1','머리2','뺨','얼굴','입1','입2','손1','손2','왼쪽 등','오른쪽 등','브로치1','브로치2','왼손','오른손'] $$;
create function public.cb_inventory_list(p_session uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare gm boolean;
begin
 if auth.uid() is null or not public.is_session_member(p_session) then raise exception 'Membership required'; end if;
 select owner_id=auth.uid() into gm from public.sessions where id=p_session;
 return coalesce((select jsonb_agg(to_jsonb(i)||jsonb_build_object('snapshot',case when gm then i.snapshot else i.snapshot-'hidden'-'memo' end,'pc_name',p.name)) from public.cb_inventory i join public.session_characters p on p.id=i.pc_id where p.session_id=p_session and (gm or p.user_id=auth.uid())), '[]'::jsonb);
end $$;
create function public.cb_inventory_grant(p_pc uuid,p_catalog uuid,p_quantity bigint,p_limit bigint,p_slots text[],p_slot_count integer,p_transfer_locked boolean,p_discard_locked boolean) returns void language plpgsql security definer set search_path='' as $$
declare sid uuid; data jsonb; left_qty bigint; batch bigint; rid uuid;
begin
 select session_id into sid from public.session_characters where id=p_pc;
 perform 1 from public.sessions where id=sid and owner_id=auth.uid() and status<>'closed' for update;
 if not found then raise exception 'GM permission required'; end if;
 if p_quantity is null or p_quantity<=0 or (p_limit is not null and p_limit<=0) or p_slots is null or not(p_slots<@public.cb_slots()) or cardinality(p_slots)<>(select count(distinct x) from unnest(p_slots) x) or p_slot_count is null or p_slot_count not between 1 and 21 or (cardinality(p_slots)>0 and p_slot_count>cardinality(p_slots)) then raise exception 'Invalid configuration'; end if;
 select case when owner_id is null then published else draft end into data from public.cb_catalog where id=p_catalog and not archived and (owner_id=auth.uid() or owner_id is null);
 if data is null then raise exception 'Catalog unavailable'; end if;
 if cardinality(p_slots)>0 and p_limit is distinct from 1 then raise exception 'Stage 2: equipment requires individual storage'; end if;
 if p_limit is not null and ceil(p_quantity::numeric/p_limit)>1000 then raise exception 'Split into smaller grant requests'; end if;
 left_qty:=p_quantity;
 while left_qty>0 loop
 batch:=least(left_qty,coalesce(p_limit,left_qty));
 insert into public.cb_inventory(pc_id,catalog_id,snapshot,quantity,stack_limit,allowed_slots,slot_count,transfer_locked,discard_locked) values(p_pc,p_catalog,data,batch,p_limit,p_slots,p_slot_count,p_transfer_locked,p_discard_locked) returning id into rid;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),'grant',rid,jsonb_build_object('pc',p_pc,'quantity',batch));
 left_qty:=left_qty-batch;
 end loop;
end $$;
-- Only GM mutations until player approval policies are implemented.
create function public.cb_inventory_action(p_item uuid,p_action text,p_target uuid default null,p_slots text[] default '{}') returns void language plpgsql security definer set search_path='' as $$
declare sid uuid; i public.cb_inventory%rowtype; old_item record;
begin
 select p.session_id into sid from public.cb_inventory a join public.session_characters p on p.id=a.pc_id where a.id=p_item;
 perform 1 from public.sessions where id=sid and owner_id=auth.uid() and status<>'closed' for update;
 if not found then raise exception 'GM permission required'; end if;
 select * into i from public.cb_inventory where id=p_item for update;
 if not found then raise exception 'Item unavailable'; end if;
 if p_action='equip' then
 if p_slots is null or cardinality(p_slots)<>i.slot_count or not(p_slots<@i.allowed_slots) or cardinality(p_slots)<>(select count(distinct x) from unnest(p_slots) x) or i.quantity<>1 then raise exception 'Invalid slots'; end if;
 for old_item in select id,equipped_slots from public.cb_inventory where pc_id=i.pc_id and id<>i.id and equipped_slots&&p_slots loop
 update public.cb_inventory set equipped_slots='{}' where id=old_item.id;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),'auto_unequip',old_item.id,jsonb_build_object('slots',old_item.equipped_slots));
 end loop;
 update public.cb_inventory set equipped_slots=p_slots where id=i.id;
 elsif p_action='unequip' then update public.cb_inventory set equipped_slots='{}' where id=i.id;
 elsif p_action='transfer' then
 if not exists(select 1 from public.session_characters where id=p_target and session_id=sid) then raise exception 'Invalid target'; end if;
 -- Hidden progress is not yet implemented; transfer is disabled for hidden items.
 if coalesce(i.snapshot->>'hidden','')<>'' then raise exception 'Hidden ability transfer pending Stage 3'; end if;
 update public.cb_inventory set pc_id=p_target,equipped_slots='{}' where id=i.id;
 elsif p_action in ('recover','discard') then delete from public.cb_inventory where id=i.id;
 else raise exception 'Invalid action'; end if;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),p_action,i.id,jsonb_build_object('old_pc',i.pc_id,'target',p_target,'old_slots',i.equipped_slots,'slots',p_slots,'quantity',i.quantity));
end $$;
revoke all on function public.cb_slots(),public.cb_inventory_list(uuid),public.cb_inventory_grant(uuid,uuid,bigint,bigint,text[],integer,boolean,boolean),public.cb_inventory_action(uuid,text,uuid,text[]) from public,anon;
grant execute on function public.cb_inventory_list(uuid),public.cb_inventory_grant(uuid,uuid,bigint,bigint,text[],integer,boolean,boolean),public.cb_inventory_action(uuid,text,uuid,text[]) to authenticated;
-- effects.sql

-- Structured, GM-approved instance effects; no client writes to authoritative values.
create table public.cb_item_effects(id bigint generated always as identity primary key,item_id uuid not null references public.cb_inventory(id) on delete cascade,target text not null check(target in ('wrath','lust','sloth','gluttony','gloom','pride','envy','courage','wisdom','temperance','justice','hp','sp','check','advantage','disadvantage')),kind text not null check(kind in ('flat','percent')),value numeric not null check(value between -100000 and 100000),group_key text, enabled boolean not null default true);
create table public.cb_effect_limits(session_id uuid references public.sessions(id) on delete cascade,target text,lo integer,hi integer,primary key(session_id,target),check(lo is null or hi is null or lo<=hi));
create table public.cb_effect_groups(session_id uuid references public.sessions(id) on delete cascade,group_key text,mode text not null check(mode in ('sum','latest')),primary key(session_id,group_key));
alter table public.cb_item_effects enable row level security;
alter table public.cb_effect_limits enable row level security;
alter table public.cb_effect_groups enable row level security;
revoke all on public.cb_item_effects,public.cb_effect_limits,public.cb_effect_groups from public,anon,authenticated;
alter table public.cb_inventory add column equipped_at timestamptz;
create function public.cb_effect_value(p_pc uuid,p_target text,p_base numeric) returns numeric language sql stable set search_path='' as $$
 with pc as (select session_id from public.session_characters where id=p_pc), ranked as (
 select e.*,coalesce(g.mode,'sum') mode,row_number() over(partition by e.target,e.kind,e.group_key order by i.equipped_at desc nulls last,e.id desc) rn
 from public.cb_item_effects e join public.cb_inventory i on i.id=e.item_id cross join pc left join public.cb_effect_groups g on g.session_id=pc.session_id and g.group_key=e.group_key
 where i.pc_id=p_pc and cardinality(i.equipped_slots)>0 and e.enabled and e.target=p_target), totals as (
 select coalesce(sum(value) filter(where kind='percent'),0) pct,coalesce(sum(value) filter(where kind='flat'),0) flat from ranked where group_key is null or mode='sum' or rn=1)
 select least(l.hi::numeric,greatest(l.lo::numeric,floor(p_base*(100+pct)/100+flat))) from totals cross join pc left join public.cb_effect_limits l on l.session_id=pc.session_id and l.target=p_target
$$;
create function public.cb_effect_result(p_pc uuid) returns jsonb language plpgsql stable set search_path='' as $$
declare c public.session_characters%rowtype; k text; b jsonb; e jsonb:='{}'; h numeric; s numeric;
begin
 select * into strict c from public.session_characters where id=p_pc; b:=c.sins||c.virtues;
 foreach k in array array['wrath','lust','sloth','gluttony','gloom','pride','envy','courage','wisdom','temperance','justice'] loop e:=e||jsonb_build_object(k,public.cb_effect_value(p_pc,k,(b->>k)::numeric)); end loop;
 h:=public.cb_effect_value(p_pc,'hp',(e->>'sloth')::numeric*5+(e->>'courage')::numeric); s:=public.cb_effect_value(p_pc,'sp',(e->>'gloom')::numeric*5);
 if h<1 or s<1 then raise exception 'Resource maximum must remain positive under existing schema'; end if;
 return jsonb_build_object('effective',e,'maxHp',h,'maxSp',s,'check',public.cb_effect_value(p_pc,'check',0),'advantage',public.cb_effect_value(p_pc,'advantage',0),'disadvantage',public.cb_effect_value(p_pc,'disadvantage',0));
end $$;
create function public.cb_refresh_resources(p_pc uuid) returns void language plpgsql set search_path='' as $$
declare r jsonb; h integer; s integer;
begin r:=public.cb_effect_result(p_pc); h:=(r->>'maxHp')::integer;s:=(r->>'maxSp')::integer; update public.session_characters set max_hp=h,max_sp=s,hp=least(hp,h),sp=least(sp,s) where id=p_pc; end $$;
create function public.cb_inventory_effect_trigger() returns trigger language plpgsql set search_path='' as $$
begin if tg_op<>'INSERT' and exists(select 1 from public.session_characters where id=old.pc_id) then perform public.cb_refresh_resources(old.pc_id); end if; if tg_op<>'DELETE' and (tg_op='INSERT' or new.pc_id is distinct from old.pc_id) then perform public.cb_refresh_resources(new.pc_id); end if; return null; end $$;
create function public.cb_equipped_timestamp() returns trigger language plpgsql set search_path='' as $$ begin if new.equipped_slots is distinct from old.equipped_slots then new.equipped_at:=clock_timestamp(); end if; return new; end $$;
create trigger cb_equipped_timestamp before update on public.cb_inventory for each row execute function public.cb_equipped_timestamp();
create constraint trigger cb_inventory_effect_refresh after insert or update or delete on public.cb_inventory deferrable initially deferred for each row execute function public.cb_inventory_effect_trigger();
create function public.cb_set_item_effects(p_item uuid,p_effects jsonb) returns void language plpgsql security definer set search_path='' as $$
declare sid uuid; pc uuid; e jsonb;
begin select c.session_id into sid from public.cb_inventory i join public.session_characters c on c.id=i.pc_id where i.id=p_item;
 perform 1 from public.sessions where id=sid and owner_id=auth.uid() and status<>'closed' for update; if not found then raise exception 'GM required'; end if;
 select pc_id into strict pc from public.cb_inventory where id=p_item; if jsonb_typeof(p_effects) is distinct from 'array' then raise exception 'Expected array'; end if;
 delete from public.cb_item_effects where item_id=p_item;
 for e in select * from jsonb_array_elements(p_effects) loop
 if e - array['target','kind','value','group','enabled'] <> '{}'::jsonb then raise exception 'Only fixed numeric effects supported'; end if;
 insert into public.cb_item_effects(item_id,target,kind,value,group_key,enabled) values(p_item,e->>'target',e->>'kind',(e->>'value')::numeric,nullif(e->>'group',''),coalesce((e->>'enabled')::boolean,true)); end loop;
 perform public.cb_refresh_resources(pc);
end $$;
create function public.cb_read_effect_result(p_pc uuid) returns jsonb language plpgsql security definer set search_path='' as $$
begin if not exists(select 1 from public.session_characters c join public.sessions s on s.id=c.session_id where c.id=p_pc and public.is_session_member(s.id) and (c.user_id=auth.uid() or s.owner_id=auth.uid())) then raise exception 'Permission denied'; end if; return public.cb_effect_result(p_pc); end $$;
revoke all on function public.cb_effect_value(uuid,text,numeric),public.cb_effect_result(uuid),public.cb_refresh_resources(uuid),public.cb_inventory_effect_trigger(),public.cb_equipped_timestamp(),public.cb_set_item_effects(uuid,jsonb),public.cb_read_effect_result(uuid) from public,anon,authenticated;
grant execute on function public.cb_set_item_effects(uuid,jsonb),public.cb_read_effect_result(uuid) to authenticated;
create or replace function public.cb_execute_check(p_request_id uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare r public.check_requests%rowtype; s public.sessions%rowtype; c public.session_characters%rowtype; a integer[]; v integer; m integer; t bigint; o text; rid uuid; eff jsonb; mode text; balance numeric; bonus integer;
begin
 select * into r from public.check_requests where id=p_request_id;
 select * into s from public.sessions where id=r.session_id for update;
 if auth.uid() is null or s.id is null or s.status='closed' or not public.is_session_member(s.id) then raise exception 'Session unavailable'; end if;
 select * into r from public.check_requests where id=p_request_id for update;
 if r.target_id is distinct from auth.uid() or r.status is distinct from 'approved' then raise exception 'Request unavailable'; end if;
 select * into c from public.session_characters where id=r.character_id and session_id=s.id and user_id=auth.uid() and is_active for share;
 if not found then raise exception 'Character inactive'; end if;
 eff:=public.cb_effect_result(c.id);
 m:=floor(((eff->'effective'->>r.stat)::numeric-10)/2)::integer;
 bonus:=(eff->>'check')::integer;
 balance:=(eff->>'advantage')::numeric-(eff->>'disadvantage')::numeric+case r.mode when 'adv' then 1 when 'dis' then -1 else 0 end;
 mode:=case when balance>0 then 'adv' when balance<0 then 'dis' else 'normal' end;
 select array_agg(floor(random()*20)::integer+1) into a from generate_series(1,case when mode='normal' then 1 else 2 end);
 v:=case when mode='adv' then greatest(a[1],a[2]) when mode='dis' then least(a[1],a[2]) else a[1] end;
 t:=v::bigint+m+r.extra+bonus;
 o:=case when v=20 then 'critical_success' when v=1 then 'critical_failure' when t>=r.dc then 'success' else 'failure' end;
 insert into public.dice_rolls(session_id,user_id,request_id,sides,rolls,chosen,stat_modifier,extra,total,outcome) values(s.id,auth.uid(),r.id,20,a,v,m,r.extra+bonus,t,o) returning id into rid;
 update public.check_requests set status='completed' where id=r.id;
 return rid;
end; $$;
-- equipment.sql

create table public.cb_equipment_policy(session_id uuid primary key references public.sessions(id) on delete cascade, equip_approval boolean not null default false, unequip_approval boolean not null default false);
create table public.cb_equipment_requests(id uuid primary key default gen_random_uuid(), session_id uuid not null references public.sessions(id) on delete cascade, item_id uuid not null, pc_id uuid not null, requester uuid not null, action text not null check(action in ('equip','unequip')), slots text[] not null, status text not null default 'pending' check(status in ('pending','approved','rejected')), created_at timestamptz not null default now());
create unique index cb_one_equipment_request on public.cb_equipment_requests(item_id) where status='pending';
alter table public.cb_inventory add column equip_approval boolean not null default false, add column unequip_approval boolean not null default false;
alter table public.cb_equipment_policy enable row level security;
alter table public.cb_equipment_requests enable row level security;
revoke all on public.cb_equipment_policy,public.cb_equipment_requests from public,anon,authenticated;
create function public.cb_equipment_settings(p_session uuid,p_equip boolean,p_unequip boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 perform 1 from public.sessions where id=p_session and owner_id=auth.uid() and status<>'closed' for update;
 if not found then raise exception 'GM required'; end if;
 insert into public.cb_equipment_policy values(p_session,p_equip,p_unequip) on conflict(session_id) do update set equip_approval=excluded.equip_approval,unequip_approval=excluded.unequip_approval;
end $$;
create function public.cb_item_equipment_settings(p_item uuid,p_equip boolean,p_unequip boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 perform 1 from public.sessions s join public.session_characters c on c.session_id=s.id join public.cb_inventory i on i.pc_id=c.id where i.id=p_item and s.owner_id=auth.uid() and s.status<>'closed' for update of s;
 if not found then raise exception 'GM required'; end if;
 update public.cb_inventory set equip_approval=p_equip,unequip_approval=p_unequip where id=p_item;
end $$;
create function public.cb_player_equipment(p_item uuid,p_action text,p_slots text[] default '{}') returns text language plpgsql security definer set search_path='' as $$
declare sid uuid; i public.cb_inventory%rowtype; policy public.cb_equipment_policy%rowtype; approval boolean; old_item record;
begin
 select c.session_id into sid from public.cb_inventory a join public.session_characters c on c.id=a.pc_id where a.id=p_item;
 perform 1 from public.sessions where id=sid and status<>'closed' for update;
 if not found or auth.uid() is null or not public.is_session_member(sid) then raise exception 'Session unavailable'; end if;
 select a.* into strict i from public.cb_inventory a join public.session_characters c on c.id=a.pc_id where a.id=p_item and c.session_id=sid and c.user_id=auth.uid() and c.is_active;
 select * into policy from public.cb_equipment_policy where session_id=sid;
 if p_action='equip' then
 if p_slots is null or cardinality(p_slots)<>i.slot_count or not(p_slots<@i.allowed_slots) or cardinality(p_slots)<>(select count(distinct x) from unnest(p_slots) x) or i.quantity<>1 then raise exception 'Invalid slots'; end if;
 approval:=i.equip_approval or coalesce(policy.equip_approval,false) or exists(select 1 from public.cb_inventory where pc_id=i.pc_id and id<>i.id and equipped_slots&&p_slots and (unequip_approval or coalesce(policy.unequip_approval,false)));
 elsif p_action='unequip' then p_slots:='{}'; approval:=i.unequip_approval or coalesce(policy.unequip_approval,false);
 else raise exception 'Invalid action'; end if;
 if exists(select 1 from public.cb_equipment_requests where item_id=i.id and status='pending') then raise exception 'Pending request exists'; end if;
 if approval then insert into public.cb_equipment_requests(session_id,item_id,pc_id,requester,action,slots) values(sid,i.id,i.pc_id,auth.uid(),p_action,p_slots); return 'pending'; end if;
 if p_action='equip' then
 for old_item in select id,equipped_slots from public.cb_inventory where pc_id=i.pc_id and id<>i.id and equipped_slots&&p_slots loop
 update public.cb_inventory set equipped_slots='{}' where id=old_item.id;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),'auto_unequip',old_item.id,jsonb_build_object('slots',old_item.equipped_slots)); end loop;
 end if;
 update public.cb_inventory set equipped_slots=p_slots where id=i.id;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),p_action,i.id,jsonb_build_object('slots',p_slots,'old_slots',i.equipped_slots)); return 'applied';
end $$;
create function public.cb_equipment_requests_list(p_session uuid) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_session_member(p_session) then raise exception 'Membership required'; end if;
 return coalesce((select jsonb_agg(to_jsonb(r)||jsonb_build_object('name',i.snapshot->>'name')) from public.cb_equipment_requests r left join public.cb_inventory i on i.id=r.item_id join public.sessions s on s.id=r.session_id where r.session_id=p_session and r.status='pending' and (r.requester=auth.uid() or s.owner_id=auth.uid())),'[]');
end $$;
create function public.cb_decide_equipment(p_request uuid,p_approve boolean) returns void language plpgsql security definer set search_path='' as $$
declare r public.cb_equipment_requests%rowtype; sid uuid;
begin
 select session_id into sid from public.cb_equipment_requests where id=p_request;
 perform 1 from public.sessions where id=sid and owner_id=auth.uid() and status<>'closed' for update;
 if not found then raise exception 'GM required'; end if;
 select * into strict r from public.cb_equipment_requests where id=p_request and status='pending' for update;
 if p_approve is true then
 if not exists(select 1 from public.cb_inventory i join public.session_characters c on c.id=i.pc_id where i.id=r.item_id and c.id=r.pc_id and c.session_id=sid and c.user_id=r.requester and c.is_active) then raise exception 'Item or character changed'; end if;
 perform public.cb_inventory_action(r.item_id,r.action,null,r.slots);
 end if;
 update public.cb_equipment_requests set status=case when p_approve is true then 'approved' else 'rejected' end where id=r.id;
end $$;
create function public.cb_save_effect_limit(p_session uuid,p_target text,p_lo integer,p_hi integer) returns void language plpgsql security definer set search_path='' as $$
declare pc uuid;
begin
 perform 1 from public.sessions where id=p_session and owner_id=auth.uid() and status<>'closed' for update; if not found then raise exception 'GM required'; end if;
 if p_target not in ('wrath','lust','sloth','gluttony','gloom','pride','envy','courage','wisdom','temperance','justice') then raise exception 'Invalid target'; end if;
 insert into public.cb_effect_limits values(p_session,p_target,p_lo,p_hi) on conflict(session_id,target) do update set lo=excluded.lo,hi=excluded.hi;
 for pc in select id from public.session_characters where session_id=p_session loop perform public.cb_refresh_resources(pc); end loop;
end $$;
create function public.cb_save_effect_group(p_session uuid,p_group text,p_mode text) returns void language plpgsql security definer set search_path='' as $$
declare pc uuid;
begin
 perform 1 from public.sessions where id=p_session and owner_id=auth.uid() and status<>'closed' for update; if not found then raise exception 'GM required'; end if;
 if coalesce(trim(p_group),'')='' then raise exception 'Group required'; end if;
 insert into public.cb_effect_groups values(p_session,p_group,p_mode) on conflict(session_id,group_key) do update set mode=excluded.mode;
 for pc in select id from public.session_characters where session_id=p_session loop perform public.cb_refresh_resources(pc); end loop;
end $$;
revoke all on function public.cb_equipment_settings(uuid,boolean,boolean),public.cb_item_equipment_settings(uuid,boolean,boolean),public.cb_player_equipment(uuid,text,text[]),public.cb_equipment_requests_list(uuid),public.cb_decide_equipment(uuid,boolean),public.cb_save_effect_limit(uuid,text,integer,integer),public.cb_save_effect_group(uuid,text,text) from public,anon,authenticated;
grant execute on function public.cb_equipment_settings(uuid,boolean,boolean),public.cb_item_equipment_settings(uuid,boolean,boolean),public.cb_player_equipment(uuid,text,text[]),public.cb_equipment_requests_list(uuid),public.cb_decide_equipment(uuid,boolean),public.cb_save_effect_limit(uuid,text,integer,integer),public.cb_save_effect_group(uuid,text,text) to authenticated;
-- equipment-extra.sql

-- Capture the entire equipment state, including policy and numeric effects, for approval revalidation.
alter table public.cb_equipment_requests add column state_snapshot jsonb;
create function public.cb_equipment_state(p_pc uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('character',to_jsonb(c),'policy',(select to_jsonb(p) from public.cb_equipment_policy p where p.session_id=c.session_id),'items',coalesce((select jsonb_agg(to_jsonb(i) order by i.id) from public.cb_inventory i where i.pc_id=c.id),'[]'),'effects',coalesce((select jsonb_agg(to_jsonb(e) order by e.id) from public.cb_item_effects e join public.cb_inventory i on i.id=e.item_id where i.pc_id=c.id),'[]'),'limits',(select jsonb_agg(to_jsonb(l) order by l.target) from public.cb_effect_limits l where l.session_id=c.session_id),'groups',(select jsonb_agg(to_jsonb(g) order by g.group_key) from public.cb_effect_groups g where g.session_id=c.session_id)) from public.session_characters c where c.id=p_pc
$$;
create function public.cb_capture_equipment_state() returns trigger language plpgsql set search_path='' as $$ begin new.state_snapshot:=public.cb_equipment_state(new.pc_id); return new; end $$;
create trigger cb_capture_equipment_state before insert on public.cb_equipment_requests for each row execute function public.cb_capture_equipment_state();
-- Never expose the private snapshot through the existing request-list RPC.
create or replace function public.cb_equipment_requests_list(p_session uuid) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not public.is_session_member(p_session) then raise exception 'Membership required'; end if;
 return coalesce((select jsonb_agg((to_jsonb(r)-'state_snapshot')||jsonb_build_object('name',i.snapshot->>'name')) from public.cb_equipment_requests r left join public.cb_inventory i on i.id=r.item_id join public.sessions s on s.id=r.session_id where r.session_id=p_session and r.status='pending' and (r.requester=auth.uid() or s.owner_id=auth.uid())),'[]');
end $$;
create or replace function public.cb_decide_equipment(p_request uuid,p_approve boolean) returns void language plpgsql security definer set search_path='' as $$
declare r public.cb_equipment_requests%rowtype; sid uuid;
begin
 select session_id into sid from public.cb_equipment_requests where id=p_request;
 perform 1 from public.sessions where id=sid and owner_id=auth.uid() and status<>'closed' for update;
 if not found then raise exception 'GM required'; end if;
 select * into strict r from public.cb_equipment_requests where id=p_request and status='pending' for update;
 if p_approve is true then
 if r.state_snapshot is null or r.state_snapshot is distinct from public.cb_equipment_state(r.pc_id) then raise exception 'State changed: reject and request again'; end if;
 if not exists(select 1 from public.cb_inventory i join public.session_characters c on c.id=i.pc_id where i.id=r.item_id and c.id=r.pc_id and c.session_id=sid and c.user_id=r.requester and c.is_active) then raise exception 'Item or character changed'; end if;
 perform public.cb_inventory_action(r.item_id,r.action,null,r.slots);
 end if;
 update public.cb_equipment_requests set status=case when p_approve is true then 'approved' else 'rejected' end where id=r.id;
end $$;
create function public.cb_read_equipment_settings(p_session uuid) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from public.sessions where id=p_session and owner_id=auth.uid()) then raise exception 'GM required'; end if;
 return jsonb_build_object('policy',coalesce((select to_jsonb(p) from public.cb_equipment_policy p where p.session_id=p_session),'{}'),'limits',coalesce((select jsonb_agg(to_jsonb(l)) from public.cb_effect_limits l where l.session_id=p_session),'[]'),'groups',coalesce((select jsonb_agg(to_jsonb(g)) from public.cb_effect_groups g where g.session_id=p_session),'[]'),'effects',coalesce((select jsonb_agg(jsonb_build_object('item_id',e.item_id,'target',e.target,'kind',e.kind,'value',e.value,'group',e.group_key,'enabled',e.enabled) order by e.id) from public.cb_item_effects e join public.cb_inventory i on i.id=e.item_id join public.session_characters c on c.id=i.pc_id where c.session_id=p_session),'[]'));
end $$;
revoke all on function public.cb_equipment_state(uuid),public.cb_capture_equipment_state(),public.cb_read_equipment_settings(uuid) from public,anon,authenticated;
grant execute on function public.cb_read_equipment_settings(uuid) to authenticated;
-- equipment-rules.sql

-- Fixed numeric requirements, evaluated against current effective stats.
alter table public.cb_inventory add column wear_requirements jsonb not null default '{}', add column incompatible_catalogs uuid[] not null default '{}';
create function public.cb_validate_wear(p_item uuid,p_slots text[]) returns void language plpgsql set search_path='' as $$
declare i public.cb_inventory%rowtype; e jsonb; k text; v jsonb;
begin
 select * into strict i from public.cb_inventory where id=p_item;
 e:=public.cb_effect_result(i.pc_id)->'effective';
 for k,v in select * from jsonb_each(i.wear_requirements) loop
 if not (e ? k) or (e->>k)::numeric < (v::text)::numeric then raise exception 'Wear requirement not met'; end if;
 end loop;
 if exists(select 1 from public.cb_inventory j where j.pc_id=i.pc_id and j.id<>i.id and cardinality(j.equipped_slots)>0 and not(j.equipped_slots&&p_slots) and (j.catalog_id=any(i.incompatible_catalogs) or i.catalog_id=any(j.incompatible_catalogs))) then raise exception 'Incompatible equipment'; end if;
end $$;
create function public.cb_save_wear_rules(p_item uuid,p_requirements jsonb,p_incompatible uuid[]) returns void language plpgsql security definer set search_path='' as $$
begin
 perform 1 from public.sessions s join public.session_characters c on c.session_id=s.id join public.cb_inventory i on i.pc_id=c.id where i.id=p_item and s.owner_id=auth.uid() and s.status<>'closed' for update of s;
 if not found then raise exception 'GM required'; end if;
 if jsonb_typeof(p_requirements) is distinct from 'object' or p_incompatible is null then raise exception 'Invalid rules'; end if;
 if exists(select 1 from jsonb_each(p_requirements) x where x.key not in ('wrath','lust','sloth','gluttony','gloom','pride','envy','courage','wisdom','temperance','justice') or jsonb_typeof(x.value)<>'number') then raise exception 'Invalid requirement'; end if;
 update public.cb_inventory set wear_requirements=p_requirements,incompatible_catalogs=p_incompatible where id=p_item;
end $$;
-- Import fixed numeric effects from a copied catalog snapshot, not from live catalog.
create function public.cb_import_snapshot_effects() returns trigger language plpgsql set search_path='' as $$
declare e jsonb;
begin
 if not(new.snapshot ? 'numeric_effects') then return new; end if;
 if jsonb_typeof(new.snapshot->'numeric_effects') is distinct from 'array' then raise exception 'Invalid numeric effects'; end if;
 for e in select * from jsonb_array_elements(new.snapshot->'numeric_effects') loop
 if e-array['target','kind','value','group','enabled'] <> '{}'::jsonb then raise exception 'Unsupported effect'; end if;
 insert into public.cb_item_effects(item_id,target,kind,value,group_key,enabled) values(new.id,e->>'target',e->>'kind',(e->>'value')::numeric,nullif(e->>'group',''),coalesce((e->>'enabled')::boolean,true));
 end loop;
 return new;
end $$;
create trigger cb_import_snapshot_effects after insert on public.cb_inventory for each row execute function public.cb_import_snapshot_effects();
create or replace function public.cb_player_equipment(p_item uuid,p_action text,p_slots text[] default '{}') returns text language plpgsql security definer set search_path='' as $$
declare sid uuid; i public.cb_inventory%rowtype; policy public.cb_equipment_policy%rowtype; approval boolean; old_item record;
begin
 select c.session_id into sid from public.cb_inventory a join public.session_characters c on c.id=a.pc_id where a.id=p_item;
 perform 1 from public.sessions where id=sid and status<>'closed' for update;
 if not found or auth.uid() is null or not public.is_session_member(sid) then raise exception 'Session unavailable'; end if;
 select a.* into strict i from public.cb_inventory a join public.session_characters c on c.id=a.pc_id where a.id=p_item and c.session_id=sid and c.user_id=auth.uid() and c.is_active;
 select * into policy from public.cb_equipment_policy where session_id=sid;
 if p_action='equip' then
 if p_slots is null or cardinality(p_slots)<>i.slot_count or not(p_slots<@i.allowed_slots) or cardinality(p_slots)<>(select count(distinct x) from unnest(p_slots) x) or i.quantity<>1 then raise exception 'Invalid slots'; end if;
 perform public.cb_validate_wear(i.id,p_slots);
 approval:=i.equip_approval or coalesce(policy.equip_approval,false) or exists(select 1 from public.cb_inventory where pc_id=i.pc_id and id<>i.id and equipped_slots&&p_slots and (unequip_approval or coalesce(policy.unequip_approval,false)));
 elsif p_action='unequip' then p_slots:='{}'; approval:=i.unequip_approval or coalesce(policy.unequip_approval,false);
 else raise exception 'Invalid action'; end if;
 if exists(select 1 from public.cb_equipment_requests where item_id=i.id and status='pending') then raise exception 'Pending request exists'; end if;
 if approval then insert into public.cb_equipment_requests(session_id,item_id,pc_id,requester,action,slots) values(sid,i.id,i.pc_id,auth.uid(),p_action,p_slots); return 'pending'; end if;
 if p_action='equip' then
 for old_item in select id,equipped_slots from public.cb_inventory where pc_id=i.pc_id and id<>i.id and equipped_slots&&p_slots loop
 update public.cb_inventory set equipped_slots='{}' where id=old_item.id;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),'auto_unequip',old_item.id,jsonb_build_object('slots',old_item.equipped_slots)); end loop;
 end if;
 update public.cb_inventory set equipped_slots=p_slots where id=i.id;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),p_action,i.id,jsonb_build_object('slots',p_slots,'old_slots',i.equipped_slots)); return 'applied';
end $$;
revoke all on function public.cb_validate_wear(uuid,text[]),public.cb_import_snapshot_effects(),public.cb_save_wear_rules(uuid,jsonb,uuid[]) from public,anon,authenticated;
grant execute on function public.cb_save_wear_rules(uuid,jsonb,uuid[]) to authenticated;
-- equipment-final.sql

-- Validate structured fixed effects at catalog write time.
create function public.cb_validate_catalog_effects() returns trigger language plpgsql set search_path='' as $$
declare d jsonb; e jsonb;
begin
 foreach d in array array[new.draft,new.published] loop
 if d is null or not(d ? 'numeric_effects') then continue; end if;
 if jsonb_typeof(d->'numeric_effects') is distinct from 'array' then raise exception 'Invalid numeric effects array'; end if;
 for e in select * from jsonb_array_elements(d->'numeric_effects') loop
 if jsonb_typeof(e) is distinct from 'object' or e-array['target','kind','value','group','enabled'] <> '{}'::jsonb or coalesce(e->>'target','') not in ('wrath','lust','sloth','gluttony','gloom','pride','envy','courage','wisdom','temperance','justice','hp','sp','check','advantage','disadvantage') or coalesce(e->>'kind','') not in ('flat','percent') or jsonb_typeof(e->'value') is distinct from 'number' or (e ? 'enabled' and jsonb_typeof(e->'enabled') is distinct from 'boolean') or (e ? 'group' and jsonb_typeof(e->'group') not in ('string','null')) then raise exception 'Invalid numeric effect'; end if;
 if (e->>'value')::numeric not between -100000 and 100000 then raise exception 'Effect outside current technical range'; end if;
 end loop;
 end loop;
 return new;
end $$;
create trigger cb_validate_catalog_effects before insert or update of draft,published on public.cb_catalog for each row execute function public.cb_validate_catalog_effects();
-- Conservative stack eligibility: no equipment, hidden state, effects or durability.
create function public.cb_plain_stack(i public.cb_inventory) returns boolean language sql stable set search_path='' as $$
 select cardinality(i.allowed_slots)=0 and cardinality(i.equipped_slots)=0 and i.snapshot->>'category' in ('소모품','재료') and coalesce(i.snapshot->>'hidden','') in ('','[]','{}') and coalesce(i.snapshot->>'durability','')='' and not exists(select 1 from public.cb_item_effects e where e.item_id=i.id) and not exists(select 1 from public.cb_equipment_requests r where r.item_id=i.id and r.status='pending')
$$;
create function public.cb_stack_key(i public.cb_inventory) returns jsonb language sql immutable set search_path='' as $$ select to_jsonb(i)-array['id','quantity','stack_limit','equipped_at'] $$;
create function public.cb_restack(p_item uuid,p_limit bigint) returns void language plpgsql security definer set search_path='' as $$
declare i public.cb_inventory%rowtype; j public.cb_inventory%rowtype; sid uuid; total numeric; remaining numeric; batch bigint; rid uuid;
begin
 select c.session_id into sid from public.cb_inventory a join public.session_characters c on c.id=a.pc_id where a.id=p_item;
 perform 1 from public.sessions where id=sid and owner_id=auth.uid() and status<>'closed' for update;
 if not found then raise exception 'GM required'; end if;
 select * into strict i from public.cb_inventory where id=p_item;
 if p_limit is not null and p_limit<=0 then raise exception 'Invalid stack limit'; end if;
 if not coalesce(public.cb_plain_stack(i),false) then raise exception 'Individual state: redistribution unavailable'; end if;
 total:=i.quantity;
 for j in select a.* from public.cb_inventory a where a.pc_id=i.pc_id and a.id<>i.id and a.stack_limit is not distinct from i.stack_limit and public.cb_stack_key(a)=public.cb_stack_key(i) and public.cb_plain_stack(a) order by a.id loop
 total:=total+j.quantity;
 delete from public.cb_inventory where id=j.id;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),'stack_merge',j.id,jsonb_build_object('target',i.id,'quantity',j.quantity));
 end loop;
 if ceil(total/coalesce(p_limit::numeric,9223372036854775807::numeric))>1000 then raise exception 'Redistribution exceeds temporary batch limit'; end if;
 remaining:=total; batch:=least(remaining,coalesce(p_limit::numeric,9223372036854775807::numeric))::bigint;
 update public.cb_inventory set quantity=batch,stack_limit=p_limit where id=i.id;
 remaining:=remaining-batch;
 while remaining>0 loop
 batch:=least(remaining,coalesce(p_limit::numeric,9223372036854775807::numeric))::bigint;
 j:=i; j.id:=gen_random_uuid(); j.quantity:=batch; j.stack_limit:=p_limit;
 insert into public.cb_inventory select (j).* returning id into rid;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),'stack_split',rid,jsonb_build_object('source',i.id,'quantity',batch));
 remaining:=remaining-batch;
 end loop;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),'restack',i.id,jsonb_build_object('total',total,'limit',p_limit));
end $$;
revoke all on function public.cb_validate_catalog_effects(),public.cb_plain_stack(public.cb_inventory),public.cb_stack_key(public.cb_inventory),public.cb_restack(uuid,bigint) from public,anon,authenticated;
grant execute on function public.cb_restack(uuid,bigint) to authenticated;
-- equipment-integration.sql

-- Caller holds the session lock. Only identical, stateless stacks are merged.
create function public.cb_merge_plain(p_item uuid,p_session uuid) returns void language plpgsql set search_path='' as $$
declare i public.cb_inventory%rowtype; j public.cb_inventory%rowtype; moved bigint; remaining bigint;
begin
 select * into i from public.cb_inventory where id=p_item;
 if not found or not coalesce(public.cb_plain_stack(i),false) then return; end if;
 remaining:=i.quantity;
 for j in select a.* from public.cb_inventory a where a.pc_id=i.pc_id and a.id<>i.id and a.stack_limit is not distinct from i.stack_limit and public.cb_stack_key(a)=public.cb_stack_key(i) and public.cb_plain_stack(a) order by a.id for update loop
 moved:=least(remaining,coalesce(j.stack_limit,9223372036854775807::bigint)-j.quantity);
 if moved<=0 then continue; end if;
 update public.cb_inventory set quantity=quantity+moved where id=j.id;
 remaining:=remaining-moved;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(p_session,auth.uid(),'stack_merge',i.id,jsonb_build_object('target',j.id,'quantity',moved));
 exit when remaining=0;
 end loop;
 if remaining=0 then delete from public.cb_inventory where id=i.id;
 elsif remaining<>i.quantity then update public.cb_inventory set quantity=remaining where id=i.id; end if;
end $$;
revoke all on function public.cb_merge_plain(uuid,uuid) from public,anon,authenticated;
create or replace function public.cb_inventory_grant(p_pc uuid,p_catalog uuid,p_quantity bigint,p_limit bigint,p_slots text[],p_slot_count integer,p_transfer_locked boolean,p_discard_locked boolean) returns void language plpgsql security definer set search_path='' as $$
declare sid uuid; data jsonb; left_qty bigint; batch bigint; rid uuid;
begin
 select session_id into sid from public.session_characters where id=p_pc;
 perform 1 from public.sessions where id=sid and owner_id=auth.uid() and status<>'closed' for update;
 if not found then raise exception 'GM permission required'; end if;
 if p_quantity is null or p_quantity<=0 or (p_limit is not null and p_limit<=0) or p_slots is null or not(p_slots<@public.cb_slots()) or cardinality(p_slots)<>(select count(distinct x) from unnest(p_slots) x) or p_slot_count is null or p_slot_count not between 1 and 21 or (cardinality(p_slots)>0 and p_slot_count>cardinality(p_slots)) then raise exception 'Invalid configuration'; end if;
 select case when owner_id is null then published else draft end into data from public.cb_catalog where id=p_catalog and not archived and (owner_id=auth.uid() or owner_id is null);
 if data is null then raise exception 'Catalog unavailable'; end if;
 if cardinality(p_slots)>0 and p_limit is distinct from 1 then raise exception 'Stage 2: equipment requires individual storage'; end if;
 if p_limit is not null and ceil(p_quantity::numeric/p_limit)>1000 then raise exception 'Split into smaller grant requests'; end if;
 left_qty:=p_quantity;
 while left_qty>0 loop
 batch:=least(left_qty,coalesce(p_limit,left_qty));
 insert into public.cb_inventory(pc_id,catalog_id,snapshot,quantity,stack_limit,allowed_slots,slot_count,transfer_locked,discard_locked) values(p_pc,p_catalog,data,batch,p_limit,p_slots,p_slot_count,p_transfer_locked,p_discard_locked) returning id into rid;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),'grant',rid,jsonb_build_object('pc',p_pc,'quantity',batch));
 left_qty:=left_qty-batch;
 perform public.cb_merge_plain(rid,sid);
 end loop;
end $$;
create or replace function public.cb_inventory_action(p_item uuid,p_action text,p_target uuid default null,p_slots text[] default '{}') returns void language plpgsql security definer set search_path='' as $$
declare sid uuid; i public.cb_inventory%rowtype; old_item record;
begin
 select p.session_id into sid from public.cb_inventory a join public.session_characters p on p.id=a.pc_id where a.id=p_item;
 perform 1 from public.sessions where id=sid and owner_id=auth.uid() and status<>'closed' for update;
 if not found then raise exception 'GM permission required'; end if;
 select * into i from public.cb_inventory where id=p_item for update;
 if not found then raise exception 'Item unavailable'; end if;
 if p_action='equip' then
 if p_slots is null or cardinality(p_slots)<>i.slot_count or not(p_slots<@i.allowed_slots) or cardinality(p_slots)<>(select count(distinct x) from unnest(p_slots) x) or i.quantity<>1 then raise exception 'Invalid slots'; end if;
 for old_item in select id,equipped_slots from public.cb_inventory where pc_id=i.pc_id and id<>i.id and equipped_slots&&p_slots loop
 update public.cb_inventory set equipped_slots='{}' where id=old_item.id;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),'auto_unequip',old_item.id,jsonb_build_object('slots',old_item.equipped_slots));
 end loop;
 update public.cb_inventory set equipped_slots=p_slots where id=i.id;
 elsif p_action='unequip' then update public.cb_inventory set equipped_slots='{}' where id=i.id;
 elsif p_action='transfer' then
 if not exists(select 1 from public.session_characters where id=p_target and session_id=sid) then raise exception 'Invalid target'; end if;
 -- Hidden progress is not yet implemented; transfer is disabled for hidden items.
 if coalesce(i.snapshot->>'hidden','')<>'' then raise exception 'Hidden ability transfer pending Stage 3'; end if;
 update public.cb_inventory set pc_id=p_target,equipped_slots='{}' where id=i.id;
 elsif p_action in ('recover','discard') then delete from public.cb_inventory where id=i.id;
 else raise exception 'Invalid action'; end if;
 insert into public.cb_inventory_log(session_id,actor,action,item_id,detail) values(sid,auth.uid(),p_action,i.id,jsonb_build_object('old_pc',i.pc_id,'target',p_target,'old_slots',i.equipped_slots,'slots',p_slots,'quantity',i.quantity));
if p_action='transfer' then perform public.cb_merge_plain(i.id,sid); end if;
end $$;
do $$ begin
if cardinality(public.cb_slots()) <> 21 then raise exception 'Slot count mismatch'; end if;
if has_table_privilege('authenticated','public.cb_inventory','SELECT') or has_table_privilege('anon','public.cb_catalog','SELECT') then raise exception 'Unexpected direct access'; end if;
end $$;
rollback;
