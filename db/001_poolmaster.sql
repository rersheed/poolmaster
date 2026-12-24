-- PoolMaster, version 1. Safe to run in a project that has other apps: everything starts with pm_.
-- Tables cannot be reached from the browser. All reading and writing goes through the functions below.

create table pm_shops(
  id bigint generated always as identity primary key,
  slug text not null unique check (slug ~ '^[a-z0-9-]{2,40}$'),
  name text not null,
  price int not null default 200 check (price between 0 and 100000),
  step int not null default 200 check (step between 0 and 100000),
  tz text not null default 'Africa/Lagos',
  day_starts int not null default 5 check (day_starts between 0 and 12), -- games after midnight count for the evening before
  game_started timestamptz
);
create table pm_staff(
  shop_id bigint not null references pm_shops on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  role text not null check (role in ('owner','attendant')),
  name text not null,
  primary key(shop_id,user_id)
);
create index on pm_staff(user_id);
create table pm_entries(
  id bigint generated always as identity primary key,
  shop_id bigint not null references pm_shops,
  name text not null check (length(name) between 1 and 24),
  kind text not null check (kind in ('regular','priority')),
  paid int not null,
  wins int not null default 0,
  status text not null default 'waiting' check (status in ('waiting','table','lost','left','refunded')),
  joined_at timestamptz not null default now(),
  seated_at timestamptz
);
create unique index pm_one_active_name on pm_entries(shop_id,lower(name)) where status in ('waiting','table');
create index on pm_entries(shop_id,joined_at);
-- Money is only ever added to this list. A refund is a new row with a minus amount.
create table pm_payments(
  id bigint generated always as identity primary key,
  shop_id bigint not null references pm_shops,
  entry_id bigint not null references pm_entries,
  kind text not null check (kind in ('entry','topup','refund')),
  how text not null check (how in ('cash','transfer')),
  amount int not null,
  extra int not null default 0, -- the part that came from priority
  at timestamptz not null default clock_timestamp(),
  by_user uuid
);
create index on pm_payments(shop_id,at);
create index on pm_payments(entry_id);
create table pm_games(
  id bigint generated always as identity primary key,
  shop_id bigint not null references pm_shops,
  winner bigint not null references pm_entries,
  loser bigint not null references pm_entries,
  streak int not null,
  started_at timestamptz not null,
  ended_at timestamptz not null default clock_timestamp(),
  voided boolean not null default false
);
create index on pm_games(shop_id,ended_at);
create index on pm_games(winner);
create index on pm_games(loser);
create table pm_counts(
  id bigint generated always as identity primary key,
  shop_id bigint not null references pm_shops,
  amount int not null check (amount between 0 and 100000000),
  expected int not null,
  at timestamptz not null default clock_timestamp(),
  by_user uuid
);
create index on pm_counts(shop_id,at);
create table pm_log(
  id bigint generated always as identity primary key,
  shop_id bigint not null references pm_shops,
  at timestamptz not null default clock_timestamp(),
  who text not null,
  what text not null,
  flag boolean not null default false -- things the owner should look at
);
create index on pm_log(shop_id,at);
-- Holds only a counter. Phones listen to it to know when to refresh.
create table pm_pulse(slug text primary key references pm_shops(slug) on update cascade on delete cascade, v bigint not null default 0);

do $$ declare t text; begin
  foreach t in array array['pm_shops','pm_staff','pm_entries','pm_payments','pm_games','pm_counts','pm_log','pm_pulse'] loop
    execute format('alter table %I enable row level security',t);
    execute format('revoke all on %I from anon, authenticated',t);
  end loop;
end $$;
grant select on pm_pulse to anon, authenticated;
create policy "anyone can see the counter" on pm_pulse for select to anon, authenticated using (true);
do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') then alter publication supabase_realtime add table pm_pulse; end if;
end $$;

-- ---------- inside helpers ----------
create function pm_naira(n int) returns text language sql immutable set search_path='' as $$ select '₦'||pg_catalog.to_char(n,'FM999,999,999') $$;

create function pm_day(s public.pm_shops, t timestamptz) returns date language sql stable set search_path='' as
$$ select ((t at time zone s.tz) - pg_catalog.make_interval(hours=>s.day_starts))::date $$;

-- Checks who is calling, and locks the shop so two taps cannot clash.
create function pm_enter(p_shop bigint, p_owner boolean default false) returns public.pm_shops
language plpgsql security definer set search_path=public as $$
declare s pm_shops; r text;
begin
  select role into r from pm_staff where shop_id=p_shop and user_id=auth.uid();
  if r is null or (p_owner and r<>'owner') then raise exception 'You do not have access to this.' using errcode='42501'; end if;
  select * into s from pm_shops where id=p_shop for update;
  return s;
end $$;

create function pm_note(p_shop bigint, p_what text, p_flag boolean default false) returns void
language plpgsql security definer set search_path=public as $$
begin
  insert into pm_log(shop_id,who,what,flag)
    values(p_shop,coalesce((select name from pm_staff where shop_id=p_shop and user_id=auth.uid()),'System'),p_what,p_flag);
  update pm_pulse set v=v+1 where slug=(select slug from pm_shops where id=p_shop);
end $$;

create function pm_queue(p_shop bigint) returns table(id bigint,name text,kind text,paid int,pos bigint)
language sql stable security definer set search_path=public as $$
  select e.id,e.name,e.kind,e.paid,row_number() over(order by (e.kind='priority') desc, case when e.kind='priority' then e.paid end desc nulls last, case when e.kind='priority' then e.id end desc nulls last, e.id)
  from pm_entries e where e.shop_id=p_shop and e.status='waiting' order by 5 $$;

create function pm_priority_price(p_shop bigint) returns int language sql stable security definer set search_path=public as $$
  select greatest(s.price,(select max(paid) from pm_entries where shop_id=s.id and status='waiting' and kind='priority'))+s.step from pm_shops s where s.id=p_shop $$;

create function pm_fill(p_shop bigint) returns void language plpgsql security definer set search_path=public as $$
declare n int; nx bigint;
begin
  loop
    select count(*) into n from pm_entries where shop_id=p_shop and status='table';
    exit when n>=2;
    select q.id into nx from pm_queue(p_shop) q where q.pos=1;
    exit when nx is null;
    update pm_entries set status='table',seated_at=clock_timestamp() where id=nx;
  end loop;
  update pm_shops set game_started=case when n<2 then null else coalesce(game_started,clock_timestamp()) end where id=p_shop;
end $$;

-- ---------- attendant ----------
create function pm_me() returns json language sql stable security definer set search_path=public as $$
  select coalesce(json_agg(json_build_object('id',s.id,'slug',s.slug,'shop',s.name,'role',t.role,'name',t.name) order by s.name),'[]')
  from pm_staff t join pm_shops s on s.id=t.shop_id where t.user_id=auth.uid() $$;

create function pm_last_game(p_shop bigint) returns public.pm_games language sql stable security definer set search_path=public as $$
  select g.* from pm_games g join pm_entries w on w.id=g.winner
  where g.id=(select max(id) from pm_games where shop_id=p_shop and not voided)
    and w.status='table' and w.wins=g.streak and g.ended_at>now()-interval '15 minutes' $$;

create function pm_state(p_shop bigint) returns json language plpgsql stable security definer set search_path=public as $$
declare s pm_shops; g pm_games;
begin
  if not exists(select 1 from pm_staff where shop_id=p_shop and user_id=auth.uid()) then raise exception 'You do not have access to this.' using errcode='42501'; end if;
  select * into s from pm_shops where id=p_shop; select * into g from pm_last_game(p_shop);
  return json_build_object('price',s.price,'step',s.step,'priority',pm_priority_price(p_shop),'started',s.game_started,
    'table',(select coalesce(json_agg(json_build_object('id',id,'name',name,'wins',wins,'paid',paid) order by seated_at,id),'[]') from pm_entries where shop_id=p_shop and status='table'),
    'queue',(select coalesce(json_agg(json_build_object('id',id,'name',name,'kind',kind,'paid',paid) order by pos),'[]') from pm_queue(p_shop)),
    'undo',case when g.id is null then null else json_build_object('id',g.id,'winner',(select name from pm_entries where id=g.winner),'loser',(select name from pm_entries where id=g.loser)) end,
    'names',(select coalesce(json_agg(n),'[]') from (select max(name) n from pm_entries where shop_id=p_shop and joined_at>now()-interval '60 days' group by lower(name) order by max(joined_at) desc limit 150) x));
end $$;

create function pm_join(p_shop bigint,p_name text,p_kind text,p_how text,p_amount int) returns text
language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); a int; e bigint; nm text:=btrim(regexp_replace(coalesce(p_name,''),'\s+',' ','g')); st text; ps bigint;
begin
  if nm='' or length(nm)>24 then raise exception 'Enter a name of up to 24 letters.'; end if;
  if p_kind not in ('regular','priority') or p_how not in ('cash','transfer') or p_kind is null or p_how is null then raise exception 'Choose the queue place and how he paid.'; end if;
  if exists(select 1 from pm_entries where shop_id=p_shop and lower(name)=lower(nm) and status in ('waiting','table')) then raise exception '% is already playing or waiting. Use another nickname.',nm; end if;
  a:=case when p_kind='priority' then pm_priority_price(p_shop) else s.price end;
  if a is distinct from p_amount then raise exception 'The price is now %. Check it with the player and try again.',pm_naira(a); end if;
  insert into pm_entries(shop_id,name,kind,paid) values(p_shop,nm,p_kind,a) returning id into e;
  insert into pm_payments(shop_id,entry_id,kind,how,amount,extra,by_user) values(p_shop,e,'entry',p_how,a,a-s.price,auth.uid());
  perform pm_fill(p_shop);
  perform pm_note(p_shop,nm||' paid '||pm_naira(a)||' by '||p_how||case when p_kind='priority' then ', priority' else '' end);
  select status into st from pm_entries where id=e; select pos into ps from pm_queue(p_shop) where id=e;
  return case when st='table' then nm||' goes to the table.' else nm||' is number '||ps||' in the queue.' end;
end $$;

create function pm_move_up(p_shop bigint,p_entry bigint,p_how text,p_amount int) returns text
language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); e pm_entries; pr int; ps bigint;
begin
  if p_how is null or p_how not in ('cash','transfer') then raise exception 'Choose how he paid.'; end if;
  select * into e from pm_entries where id=p_entry and shop_id=p_shop and status='waiting';
  if e.id is null then raise exception 'He is no longer in the queue.'; end if;
  select pos into ps from pm_queue(p_shop) where id=e.id;
  if ps=1 then raise exception '% is already first.',e.name; end if;
  pr:=pm_priority_price(p_shop);
  if pr-e.paid is distinct from p_amount then raise exception 'The price changed. He now adds %.',pm_naira(pr-e.paid); end if;
  update pm_entries set kind='priority',paid=pr where id=e.id;
  insert into pm_payments(shop_id,entry_id,kind,how,amount,extra,by_user) values(p_shop,e.id,'topup',p_how,pr-e.paid,pr-e.paid,auth.uid());
  perform pm_note(p_shop,e.name||' added '||pm_naira(pr-e.paid)||' by '||p_how||' to move up, '||pm_naira(pr)||' in total');
  return e.name||' is now first in the queue.';
end $$;

create function pm_win(p_shop bigint,p_winner bigint,p_loser bigint) returns text
language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); w pm_entries; l pm_entries; nx text;
begin
  select * into w from pm_entries where id=p_winner and shop_id=p_shop and status='table';
  select * into l from pm_entries where id=p_loser and shop_id=p_shop and status='table';
  if w.id is null or l.id is null or w.id=l.id then raise exception 'The table has changed. Check who is playing and try again.'; end if;
  update pm_entries set wins=wins+1 where id=w.id;
  update pm_entries set status='lost' where id=l.id;
  insert into pm_games(shop_id,winner,loser,streak,started_at) values(p_shop,w.id,l.id,w.wins+1,coalesce(s.game_started,now()));
  update pm_shops set game_started=null where id=p_shop;
  perform pm_fill(p_shop); perform pm_note(p_shop,w.name||' beat '||l.name);
  select name into nx from pm_entries where shop_id=p_shop and status='table' and id<>w.id;
  return w.name||' stays on. '||coalesce(nx||' is next.','Waiting for a challenger.');
end $$;

create function pm_undo_win(p_shop bigint,p_game bigint) returns text
language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); g pm_games; w text; l text;
begin
  select * into g from pm_last_game(p_shop);
  if g.id is null or g.id is distinct from p_game then raise exception 'That result can no longer be undone.'; end if;
  select name into w from pm_entries where id=g.winner; select name into l from pm_entries where id=g.loser;
  if exists(select 1 from pm_entries where shop_id=p_shop and lower(name)=lower(l) and status in ('waiting','table')) then raise exception '% has already paid again. Refund that entry first.',l; end if;
  update pm_entries set status='waiting',seated_at=null where shop_id=p_shop and status='table' and id<>g.winner;
  update pm_entries set status='table' where id=g.loser;
  update pm_entries set wins=wins-1 where id=g.winner;
  update pm_games set voided=true where id=g.id;
  update pm_shops set game_started=g.started_at where id=p_shop;
  perform pm_note(p_shop,'Undone: '||w||' beat '||l,true);
  return 'Result undone. The owner can see this.';
end $$;

create function pm_leave(p_shop bigint,p_entry bigint) returns text
language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); e pm_entries;
begin
  select * into e from pm_entries where id=p_entry and shop_id=p_shop and status='table';
  if e.id is null or e.wins=0 then raise exception 'Only a winner on the table can leave.'; end if;
  update pm_entries set status='left' where id=e.id;
  update pm_shops set game_started=null where id=p_shop;
  perform pm_fill(p_shop); perform pm_note(p_shop,e.name||' left the table after '||e.wins||case when e.wins=1 then ' win' else ' wins' end);
  return e.name||' has left.';
end $$;

create function pm_refund(p_shop bigint,p_entry bigint) returns text
language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); e pm_entries; t text;
begin
  select * into e from pm_entries where id=p_entry and shop_id=p_shop and (status='waiting' or (status='table' and wins=0));
  if e.id is null then raise exception 'This player can no longer be refunded.'; end if;
  select string_agg(pm_naira(a)||' '||how,', ' order by how) into t from (select how,sum(amount)::int a from pm_payments where entry_id=e.id group by how) x;
  insert into pm_payments(shop_id,entry_id,kind,how,amount,extra,by_user)
    select p_shop,e.id,'refund',how,-sum(amount),-sum(extra),auth.uid() from pm_payments where entry_id=e.id group by how;
  update pm_entries set status='refunded' where id=e.id;
  if e.status='table' then update pm_shops set game_started=null where id=p_shop; perform pm_fill(p_shop); end if;
  perform pm_note(p_shop,'Refund to '||e.name||': '||t||case when e.status='table' then ', after being called to the table' else '' end,true);
  return e.name||' was refunded '||pm_naira(e.paid)||'.';
end $$;

create function pm_cash_expected(s public.pm_shops,d date) returns int language sql stable security definer set search_path=public as $$
  select coalesce(sum(amount),0)::int from pm_payments where shop_id=s.id and how='cash' and at>now()-interval '400 days' and pm_day(s,at)=d $$;

-- The attendant is not told the expected amount, so the count stays honest.
create function pm_count_cash(p_shop bigint,p_amount int) returns text language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); x int;
begin
  if p_amount is null or p_amount<0 then raise exception 'Enter the cash you counted.'; end if;
  x:=pm_cash_expected(s,pm_day(s,now()));
  insert into pm_counts(shop_id,amount,expected,by_user) values(p_shop,p_amount,x,auth.uid());
  perform pm_note(p_shop,'Cash counted: '||pm_naira(p_amount),p_amount<>x);
  return 'Saved. The owner can see your count of '||pm_naira(p_amount)||'.';
end $$;

-- ---------- owner ----------
create function pm_settings(p_shop bigint,p_price int,p_step int) returns text language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop,true);
begin
  if p_price is null or p_step is null or p_price not between 0 and 100000 or p_step not between 0 and 100000 then raise exception 'Enter prices from ₦0 to ₦100,000.'; end if;
  update pm_shops set price=p_price,step=p_step where id=p_shop;
  perform pm_note(p_shop,'Prices changed: entry '||pm_naira(p_price)||', priority step '||pm_naira(p_step),true);
  return 'Prices saved.';
end $$;

create function pm_report(p_shop bigint,p_day date default null) returns json language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop,true); td date:=pm_day(s,now()); d date:=coalesce(p_day,td); f timestamptz; t timestamptz;
begin
  f:=(d::timestamp+make_interval(hours=>s.day_starts)) at time zone s.tz; t:=((d+1)::timestamp+make_interval(hours=>s.day_starts)) at time zone s.tz;
  return (select json_build_object('day',d,'today',td,'price',s.price,'step',s.step,
    'total',coalesce(sum(amount),0),'cash',coalesce(sum(amount) filter(where how='cash'),0),'transfer',coalesce(sum(amount) filter(where how='transfer'),0),
    'priority',coalesce(sum(extra),0),'refunds',coalesce(-sum(amount) filter(where kind='refund'),0),
    'games',(select count(*) from pm_games where shop_id=s.id and not voided and ended_at>=f and ended_at<t),
    'entries',(select coalesce(json_object_agg(status,n),'{}') from (select status,count(*) n from pm_entries where shop_id=s.id and joined_at>=f and joined_at<t group by status) x),
    'slow',(select coalesce(json_agg(json_build_object('at',g.ended_at,'w',w.name,'l',l.name,'min',round(extract(epoch from g.ended_at-g.started_at)/60)) order by g.id),'[]')
      from pm_games g join pm_entries w on w.id=g.winner join pm_entries l on l.id=g.loser where g.shop_id=s.id and not g.voided and g.ended_at>=f and g.ended_at<t and g.ended_at-g.started_at>interval '25 minutes'),
    'counts',(select coalesce(json_agg(json_build_object('at',c.at,'amount',c.amount,'expected',c.expected,'who',coalesce(st.name,'')) order by c.id desc),'[]') from pm_counts c left join pm_staff st on st.shop_id=c.shop_id and st.user_id=c.by_user where c.shop_id=s.id and c.at>=f and c.at<t),
    'week',(select json_agg(json_build_object('day',x::date,'total',(select coalesce(sum(amount),0) from pm_payments p where p.shop_id=s.id
        and p.at>=(x::timestamp+make_interval(hours=>s.day_starts)) at time zone s.tz and p.at<(x::timestamp+make_interval(days=>1,hours=>s.day_starts)) at time zone s.tz)) order by x) from generate_series((d-6)::timestamp,d::timestamp,'1 day') x),
    'log',(select coalesce(json_agg(json_build_object('at',at,'who',who,'what',what,'flag',flag) order by id desc),'[]') from (select * from pm_log where shop_id=s.id and at>=f and at<t order by id desc limit 300) x))
  from pm_payments where shop_id=s.id and at>=f and at<t);
end $$;

-- ---------- players (no login). No money or staff details in here ----------
create function pm_public(p_slug text) returns json language sql stable security definer set search_path=public as $$
  select json_build_object('shop',s.name,'price',s.price,'priority',pm_priority_price(s.id),
    'table',(select coalesce(json_agg(json_build_object('name',name,'wins',wins) order by seated_at,id),'[]') from pm_entries where shop_id=s.id and status='table'),
    'queue',(select coalesce(json_agg(json_build_object('name',name,'kind',kind) order by pos),'[]') from pm_queue(s.id)),
    'minutes',(select coalesce(greatest(1,round(percentile_cont(0.5) within group(order by extract(epoch from ended_at-started_at)/60))),10) from (select * from pm_games where shop_id=s.id and not voided order by id desc limit 30) g))
  from pm_shops s where s.slug=p_slug $$;

-- ---------- set-up, run by you in the SQL editor only ----------
create function pm_new_shop(p_slug text,p_name text) returns text language plpgsql set search_path=public as $$
begin insert into pm_shops(slug,name) values(p_slug,p_name); insert into pm_pulse(slug) values(p_slug); return 'Shop '||p_name||' created.'; end $$;
create function pm_set_staff(p_slug text,p_email text,p_role text,p_name text) returns text language plpgsql set search_path=public as $$
declare u uuid;
begin
  select id into u from auth.users where lower(email)=lower(p_email);
  if u is null then raise exception 'No user with that email. Add him first under Authentication, Users.'; end if;
  insert into pm_staff(shop_id,user_id,role,name) select id,u,p_role,p_name from pm_shops where slug=p_slug
    on conflict(shop_id,user_id) do update set role=excluded.role,name=excluded.name;
  if not found then raise exception 'No shop called %.',p_slug; end if;
  return p_name||' is now '||p_role||'.';
end $$;

do $$ declare r record; begin
  for r in select p.oid::regprocedure f,p.proname n from pg_proc p where p.pronamespace='public'::regnamespace and p.proname like 'pm\_%' loop
    execute format('revoke all on function %s from public, anon, authenticated',r.f);
    if r.n in ('pm_me','pm_state','pm_join','pm_move_up','pm_win','pm_undo_win','pm_leave','pm_refund','pm_count_cash','pm_settings','pm_report') then execute format('grant execute on function %s to authenticated',r.f); end if;
    if r.n='pm_public' then execute format('grant execute on function %s to anon, authenticated',r.f); end if;
  end loop;
end $$;
