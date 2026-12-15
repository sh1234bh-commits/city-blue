select 'profiles' as table_name,count(*) as rows from public.profiles union all
select 'sessions' as table_name,count(*) as rows from public.sessions union all
select 'session_members' as table_name,count(*) as rows from public.session_members union all
select 'messages' as table_name,count(*) as rows from public.messages union all
select 'characters' as table_name,count(*) as rows from public.characters union all
select 'session_characters' as table_name,count(*) as rows from public.session_characters union all
select 'character_requests' as table_name,count(*) as rows from public.character_requests union all
select 'check_requests' as table_name,count(*) as rows from public.check_requests union all
select 'dice_rolls' as table_name,count(*) as rows from public.dice_rolls;
select cardinality(public.cb_slots()) as slots;
select relname,relrowsecurity from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and relname like 'cb_%' and relkind='r';
