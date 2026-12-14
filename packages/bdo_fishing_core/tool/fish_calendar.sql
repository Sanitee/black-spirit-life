-- Fish Enjoyers v1. Private data is accessible only through this RPC.
begin;
create schema bsl_fish;
revoke all on schema bsl_fish from public, anon, authenticated;
create table bsl_fish.players (
  player uuid primary key references auth.users on delete cascade,
  days jsonb, window_start timestamptz not null default now(), attempts int not null default 0
);
create table bsl_fish.links (
  id uuid primary key default gen_random_uuid(),
  host uuid not null references bsl_fish.players on delete cascade,
  guest uuid references bsl_fish.players on delete cascade,
  host_day date, guest_day date, digest bytea unique, expires timestamptz,
  check(host <> guest),
  check(expires is not null or (guest is not null and host_day is not null and guest_day is not null))
);
create unique index fish_open_host on bsl_fish.links(host) where expires is not null;
create unique index fish_open_guest on bsl_fish.links(guest) where expires is not null;
create index fish_by_host on bsl_fish.links(host);
create index fish_by_guest on bsl_fish.links(guest);
create unique index fish_pair on bsl_fish.links(least(host,guest), greatest(host,guest)) where guest is not null;
alter table bsl_fish.players enable row level security;
alter table bsl_fish.links enable row level security;
revoke all on all tables in schema bsl_fish from public,anon,authenticated;

create view bsl_fish.peers with (security_invoker=true) as
 select id,host as player,guest as other,host_day as first_day,guest_day as other_day from bsl_fish.links where expires is null
 union all
 select id,guest,host,guest_day,host_day from bsl_fish.links where expires is null;
revoke all on bsl_fish.peers from public,anon,authenticated;

create function public.fish_calendar(op text, arg jsonb default '{}')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  link bsl_fish.links%rowtype;
  code text; start_day date; cutoff date; count_ops int; other_player uuid;
begin
  if me is null then raise insufficient_privilege; end if;
  if op is null or op not in ('status','invite','join','accept','remove','sync') or pg_column_size(arg)>160000 then
    raise exception 'Invalid request'; end if;
  if op in ('invite','join','accept','remove') then
    -- Serialize membership changes, including two people using the same code.
    perform pg_advisory_xact_lock(903776211);
    delete from bsl_fish.links where expires <= now();
  end if;
  insert into bsl_fish.players(player) values (me) on conflict do nothing;
  if op in ('invite','join') then
    update bsl_fish.players set attempts = case when window_start < now()-interval '10 minutes' then 1 else attempts+1 end,
      window_start = case when window_start < now()-interval '10 minutes' then now() else window_start end
      where player=me returning attempts into count_ops;
    if count_ops>12 then return '{"error":"rate"}'; end if;
    if (select count(*) from bsl_fish.peers where player=me)>=5 then return '{"error":"limit"}'; end if;
  end if;
  if op in ('accept','join') then
    start_day := (arg->>'day')::date;
    if start_day is null or abs(start_day-current_date)>1 then return '{"error":"date"}'; end if;
  end if;
  case op
  when 'invite' then
    if exists(select from bsl_fish.links where host=me and expires is not null) then return '{"error":"pending"}'; end if;
    code := upper(left(replace(gen_random_uuid()::text,'-',''),12)||left(gen_random_uuid()::text,4));
    insert into bsl_fish.links(host,digest,expires)
      values(me,sha256(convert_to(code,'UTF8')),now()+interval '15 minutes');
  when 'join' then
    select * into link from bsl_fish.links where digest=sha256(convert_to(arg->>'code','UTF8'))
      and expires>now() and guest is null and host<>me;
    if not found then return '{"error":"invalid"}'; end if;
    if exists(select from bsl_fish.links where guest=me and expires is not null) then return '{"error":"pending"}'; end if;
    if exists(select from bsl_fish.links where (host,guest) in ((me,link.host),(link.host,me))) then return '{"error":"duplicate"}'; end if;
    update bsl_fish.links set guest=me,guest_day=start_day,digest=null where id=link.id;
  when 'accept' then
    select * into link from bsl_fish.links where id=(arg->>'id')::uuid and host=me and guest is not null and expires>now();
    if not found then return '{"error":"expired"}'; end if;
    if exists(select from bsl_fish.peers where player in(me,link.guest) group by player having count(*)>=5) then return '{"error":"limit"}'; end if;
    update bsl_fish.links set host_day=start_day,expires=null where id=link.id;
  when 'remove' then
    delete from bsl_fish.links where id=(arg->>'id')::uuid and me in(host,guest) returning * into link;
    if found then
      other_player:=case when me=link.host then link.guest else link.host end;
      perform 1 from bsl_fish.players where player in (me,other_player) order by player for update;
      update bsl_fish.players p set days=(
        select jsonb_object_agg(d.key,d.value) from jsonb_each(p.days) d
        where d.key::date >= (select min(first_day) from bsl_fish.peers where player=p.player)
      ) where player in(me,other_player) and days is not null;
    end if;
  when 'sync' then
    perform 1 from bsl_fish.players where player=me for update;
    select min(first_day) into cutoff from bsl_fish.peers where player=me;
    if cutoff is not null then
      if jsonb_typeof(arg->'days') is distinct from 'object' or exists (
        select from jsonb_each(arg->'days') x where x.key !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
        or x.key::date>current_date+1 or jsonb_typeof(x.value)<>'number' or x.value::text !~ '^[0-9]{1,16}$'
        or x.value::text::numeric > 9007199254740991
      ) then return '{"error":"invalid_days"}'; end if;
      update bsl_fish.players set days=coalesce((
        select jsonb_object_agg(x.key,x.value) from jsonb_each(arg->'days') x where x.key::date>=cutoff
      ),'{}') where player=me;
    end if;
  else null;
  end case;
  return jsonb_build_object(
    'code',code,
    'first',(select min(first_day) from bsl_fish.peers where player=me),
    'pending',coalesce((select jsonb_agg(jsonb_build_object('id',id,'expires',expires,
       'type',case when guest=me then 'sent' when guest is null then 'code' else 'request' end) order by expires)
       from bsl_fish.links where me in(host,guest) and expires>now()),'[]'),
    'friends',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'start',q.other_day,
       'days', case when p.days is null then null else coalesce((select jsonb_object_agg(x.key,x.value)
         from jsonb_each(p.days) x where x.key::date>=q.other_day),'{}') end) order by q.id)
       from bsl_fish.peers q join bsl_fish.players p on p.player=q.other where q.player=me),'[]')
  );
end; $$;
revoke all on function public.fish_calendar(text,jsonb) from public,anon,authenticated;
grant execute on function public.fish_calendar(text,jsonb) to authenticated;
commit;
