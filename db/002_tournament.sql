-- PoolMaster, version 2: tournaments, and a 100 naira priority step. Run after 001.

alter table pm_shops alter column step set default 100;
update pm_shops set step=100;

create table pm_cups(
  id bigint generated always as identity primary key,
  shop_id bigint not null references pm_shops,
  name text not null check (length(name) between 1 and 30),
  rounds int not null check (rounds between 1 and 5), -- up to 2, 4, 8, 16 or 32 players
  fee int not null check (fee between 0 and 1000000),
  p1 int not null check (p1 between 0 and 10000000),
  p2 int not null check (p2 between 0 and 10000000),
  p3 int not null check (p3 between 0 and 10000000),
  wins int not null default 1 check (wins between 1 and 3),       -- wins needed in each match
  final_wins int not null default 1 check (final_wins between 1 and 3),
  status text not null default 'open' check (status in ('open','live','done','closed','cancelled')),
  played_rounds int, -- fewer than rounds when few players enter
  paid int[] not null default '{}', -- places whose prize has been paid
  created_at timestamptz not null default now()
);
create unique index pm_one_cup on pm_cups(shop_id) where status in ('open','live','done');
create table pm_cup_players(
  id bigint generated always as identity primary key,
  cup_id bigint not null references pm_cups,
  name text not null check (length(name) between 1 and 24),
  active boolean not null default true
);
create unique index pm_one_cup_name on pm_cup_players(cup_id,lower(name)) where active;
create table pm_cup_matches(
  id bigint generated always as identity primary key,
  cup_id bigint not null references pm_cups,
  round int not null, -- 0 is the first round, -1 is the third-place match
  pos int not null,
  a bigint references pm_cup_players, b bigint references pm_cup_players, w bigint references pm_cup_players,
  sa int not null default 0, sb int not null default 0,
  unique(cup_id,round,pos)
);
create index on pm_cup_matches(a); create index on pm_cup_matches(b); create index on pm_cup_matches(w);
create table pm_cup_games(
  id bigint generated always as identity primary key,
  match_id bigint not null references pm_cup_matches,
  side text not null check (side in ('a','b')),
  at timestamptz not null default clock_timestamp(),
  voided boolean not null default false
);
create index on pm_cup_games(match_id);

alter table pm_payments alter column entry_id drop not null;
alter table pm_payments add column cup_id bigint references pm_cups, add column cup_player bigint references pm_cup_players;
create index on pm_payments(cup_id); create index on pm_payments(cup_player);
alter table pm_payments drop constraint pm_payments_kind_check;
alter table pm_payments add constraint pm_payments_kind_check check (kind in ('entry','topup','refund','cup','cup_refund','prize'));
alter table pm_payments add constraint pm_payments_for check (entry_id is not null or cup_id is not null);

do $$ declare t text; begin
  foreach t in array array['pm_cups','pm_cup_players','pm_cup_matches','pm_cup_games'] loop
    execute format('alter table %I enable row level security',t);
    execute format('revoke all on %I from anon, authenticated',t);
  end loop;
end $$;

-- ---------- inside helpers ----------
create function pm_cup(p_shop bigint) returns public.pm_cups language sql stable security definer set search_path=public as $$
  select * from pm_cups where shop_id=p_shop and status in ('open','live','done') $$;

-- The match to play now: round by round, with third place just before the final.
create function pm_cup_now(p_cup bigint) returns bigint language sql stable security definer set search_path=public as $$
  select m.id from pm_cup_matches m join pm_cups c on c.id=m.cup_id
  where m.cup_id=p_cup and c.status='live' and m.a is not null and m.b is not null and m.w is null
  order by case when m.round=-1 then c.played_rounds-1.5 else m.round end, m.pos limit 1 $$;

create function pm_cup_round(p_round int,p_rounds int) returns text language sql immutable set search_path='' as $$
  select case when p_round=-1 then 'Third-place match' when p_round=p_rounds-1 then 'Final' when p_round=p_rounds-2 then 'Semi-final' when p_round=p_rounds-3 then 'Quarter-final' else 'Round of '||(2^(p_rounds-p_round))::int end $$;

create function pm_cup_through(p_match bigint,p_player bigint) returns void language plpgsql security definer set search_path=public as $$
declare m pm_cup_matches; c pm_cups; l bigint;
begin
  update pm_cup_matches set w=p_player where id=p_match returning * into m;
  select * into c from pm_cups where id=m.cup_id;
  if m.round=-1 then return; end if;
  if m.round=c.played_rounds-1 then update pm_cups set status='done' where id=c.id; return; end if;
  update pm_cup_matches set a=case when m.pos%2=0 then p_player else a end, b=case when m.pos%2=1 then p_player else b end
    where cup_id=c.id and round=m.round+1 and pos=m.pos/2;
  l:=case when p_player=m.a then m.b else m.a end;
  if m.round=c.played_rounds-2 and l is not null then
    update pm_cup_matches set a=case when m.pos=0 then l else a end, b=case when m.pos=1 then l else b end where cup_id=c.id and round=-1;
    -- With three players one semi-final has no opponent, so its loser does not exist and the other loser is third.
    if m.round=0 and exists(select 1 from pm_cup_matches where cup_id=c.id and round=0 and b is null) then update pm_cup_matches set w=l where cup_id=c.id and round=-1; end if;
  end if;
end $$;

create function pm_cup_apply(p_match bigint,p_side text) returns void language plpgsql security definer set search_path=public as $$
declare m pm_cup_matches; c pm_cups; need int;
begin
  update pm_cup_matches set sa=sa+(p_side='a')::int, sb=sb+(p_side='b')::int where id=p_match returning * into m;
  select * into c from pm_cups where id=m.cup_id;
  need:=case when m.round=c.played_rounds-1 then c.final_wins else c.wins end;
  if greatest(m.sa,m.sb)>=need then perform pm_cup_through(m.id,case when p_side='a' then m.a else m.b end); end if;
end $$;

create function pm_cup_json(p_shop bigint) returns json language plpgsql stable security definer set search_path=public as $$
declare c pm_cups:=pm_cup(p_shop); n bigint; f pm_cup_matches; t pm_cup_matches; second bigint;
begin
  if c.id is null then return null; end if;
  n:=pm_cup_now(c.id);
  if c.status='done' then
    select * into f from pm_cup_matches where cup_id=c.id and round=c.played_rounds-1; select * into t from pm_cup_matches where cup_id=c.id and round=-1;
    second:=case when f.w=f.a then f.b else f.a end;
  end if;
  return json_build_object('name',c.name,'rounds',c.rounds,'size',(2^c.rounds)::int,'fee',c.fee,'prizes',array[c.p1,c.p2,c.p3],'wins',c.wins,'final_wins',c.final_wins,
    'status',c.status,'played',c.played_rounds,'paid',c.paid,'now',n,
    'players',(select coalesce(json_agg(json_build_object('id',id,'name',name) order by id),'[]') from pm_cup_players where cup_id=c.id and active),
    'matches',(select coalesce(json_agg(json_build_object('id',m.id,'round',m.round,'pos',m.pos,'a',a.name,'b',b.name,'sa',m.sa,'sb',m.sb,'w',case when m.w is null then null when m.w=m.a then 'a' else 'b' end) order by m.round,m.pos),'[]')
      from pm_cup_matches m left join pm_cup_players a on a.id=m.a left join pm_cup_players b on b.id=m.b where m.cup_id=c.id),
    'winners',case when c.status='done' then json_build_array((select name from pm_cup_players where id=f.w),(select name from pm_cup_players where id=second),(select name from pm_cup_players where id=t.w)) end);
end $$;

-- Regular players who must be refunded when the draw closes the queue: everyone who has not finished a game.
create function pm_closing(p_shop bigint) returns json language sql stable security definer set search_path=public as $$
  select json_build_object('n',count(*),'sum',coalesce(sum(paid),0)) from pm_entries where shop_id=p_shop and (status='waiting' or (status='table' and wins=0)) $$;

-- ---------- owner ----------
create function pm_cup_save(p_shop bigint,p_name text,p_rounds int,p_fee int,p_p1 int,p_p2 int,p_p3 int,p_wins int,p_final int) returns text
language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop,true); c pm_cups:=pm_cup(p_shop); nm text:=btrim(coalesce(p_name,'')); n int;
begin
  if nm='' or length(nm)>30 then raise exception 'Give the tournament a name of up to 30 letters.'; end if;
  if p_rounds is null or p_rounds not between 1 and 5 or p_wins is null or p_wins not between 1 and 3 or p_final is null or p_final not between 1 and 3 then raise exception 'Choose the rounds and wins needed.'; end if;
  if p_fee is null or p_fee not between 0 and 1000000 or p_p1 is null or p_p2 is null or p_p3 is null or least(p_p1,p_p2,p_p3)<0 or greatest(p_p1,p_p2,p_p3)>10000000 then raise exception 'Check the fee and prizes.'; end if;
  if c.id is null then
    insert into pm_cups(shop_id,name,rounds,fee,p1,p2,p3,wins,final_wins) values(p_shop,nm,p_rounds,p_fee,p_p1,p_p2,p_p3,p_wins,p_final);
    perform pm_note(p_shop,nm||' opened: '||pm_naira(p_fee)||' to enter, prizes '||pm_naira(p_p1)||', '||pm_naira(p_p2)||', '||pm_naira(p_p3));
    return 'Registration is open.';
  end if;
  if c.status<>'open' then raise exception 'Settings are locked after the draw.'; end if;
  select count(*) into n from pm_cup_players where cup_id=c.id and active;
  if n>2^p_rounds then raise exception '% players have registered, so choose more rounds.',n; end if;
  if n>0 and p_fee<>c.fee then raise exception 'The entry fee is locked because players have already paid it.'; end if;
  update pm_cups set name=nm,rounds=p_rounds,fee=p_fee,p1=p_p1,p2=p_p2,p3=p_p3,wins=p_wins,final_wins=p_final where id=c.id;
  perform pm_note(p_shop,nm||' settings changed: '||pm_naira(p_fee)||' to enter, prizes '||pm_naira(p_p1)||', '||pm_naira(p_p2)||', '||pm_naira(p_p3),true);
  return 'Settings saved.';
end $$;

create function pm_cup_cancel(p_shop bigint) returns text language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop,true); c pm_cups:=pm_cup(p_shop); n int;
begin
  if c.id is null or c.status<>'open' then raise exception 'Only a tournament that has not started can be cancelled.'; end if;
  insert into pm_payments(shop_id,cup_id,cup_player,kind,how,amount,by_user)
    select p_shop,c.id,p.cup_player,'cup_refund',p.how,-p.amount,auth.uid() from pm_payments p join pm_cup_players x on x.id=p.cup_player where p.cup_id=c.id and p.kind='cup' and x.active;
  get diagnostics n=row_count;
  update pm_cup_players set active=false where cup_id=c.id;
  update pm_cups set status='cancelled' where id=c.id;
  perform pm_note(p_shop,c.name||' cancelled. Entry fees returned: '||n||' x '||pm_naira(c.fee),true);
  return 'Tournament cancelled. Return '||pm_naira(c.fee)||' to each of '||n||' players.';
end $$;

-- ---------- attendant and owner ----------
create function pm_cup_join(p_shop bigint,p_name text,p_how text,p_amount int) returns text language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); c pm_cups:=pm_cup(p_shop); nm text:=btrim(regexp_replace(coalesce(p_name,''),'\s+',' ','g')); i bigint;
begin
  if c.id is null or c.status<>'open' then raise exception 'Registration is not open.'; end if;
  if nm='' or length(nm)>24 then raise exception 'Enter a name of up to 24 letters.'; end if;
  if p_how is null or p_how not in ('cash','transfer') then raise exception 'Choose how he paid.'; end if;
  if p_amount is distinct from c.fee then raise exception 'The entry fee is now %. Check it with the player and try again.',pm_naira(c.fee); end if;
  if (select count(*) from pm_cup_players where cup_id=c.id and active)>=2^c.rounds then raise exception 'All places are taken.'; end if;
  if exists(select 1 from pm_cup_players where cup_id=c.id and active and lower(name)=lower(nm)) then raise exception '% is already registered. Use another nickname.',nm; end if;
  insert into pm_cup_players(cup_id,name) values(c.id,nm) returning id into i;
  insert into pm_payments(shop_id,cup_id,cup_player,kind,how,amount,by_user) values(p_shop,c.id,i,'cup',p_how,c.fee,auth.uid());
  perform pm_note(p_shop,nm||' paid '||pm_naira(c.fee)||' by '||p_how||' for '||c.name);
  return nm||' is registered.';
end $$;

create function pm_cup_refund(p_shop bigint,p_player bigint) returns text language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); c pm_cups:=pm_cup(p_shop); x pm_cup_players;
begin
  select * into x from pm_cup_players where id=p_player and cup_id=c.id and active;
  if c.status is distinct from 'open' or x.id is null then raise exception 'This player can no longer be refunded.'; end if;
  insert into pm_payments(shop_id,cup_id,cup_player,kind,how,amount,by_user) select p_shop,c.id,x.id,'cup_refund',how,-amount,auth.uid() from pm_payments where cup_player=x.id and kind='cup';
  update pm_cup_players set active=false where id=x.id;
  perform pm_note(p_shop,'Refund to '||x.name||': '||pm_naira(c.fee)||', '||c.name,true);
  return x.name||' was refunded '||pm_naira(c.fee)||'.';
end $$;

-- p_refund is the amount the screen showed. It must still be right, because the draw closes the queue and refunds it.
create function pm_cup_draw(p_shop bigint,p_refund int) returns text language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); c pm_cups:=pm_cup(p_shop); n int; r int:=0; z json; k int; i int; ps bigint[]; m record;
begin
  if c.id is null or c.status<>'open' then raise exception 'There is no tournament waiting for a draw.'; end if;
  select array_agg(id order by random()),count(*) into ps,n from pm_cup_players where cup_id=c.id and active;
  if n<2 then raise exception 'At least two players must register first.'; end if;
  z:=pm_closing(p_shop);
  if (z->>'sum')::int is distinct from p_refund then raise exception 'The queue has changed. The draw will now refund %. Tap again to confirm.',pm_naira((z->>'sum')::int); end if;
  insert into pm_payments(shop_id,entry_id,kind,how,amount,extra,by_user)
    select p_shop,e.id,'refund',p.how,-sum(p.amount),-sum(p.extra),auth.uid() from pm_entries e join pm_payments p on p.entry_id=e.id
    where e.shop_id=p_shop and (e.status='waiting' or (e.status='table' and e.wins=0)) group by e.id,p.how;
  update pm_entries set status=case when status='table' and wins>0 then 'left' else 'refunded' end where shop_id=p_shop and status in ('waiting','table');
  update pm_shops set game_started=null where id=p_shop;
  while 2^r<n loop r:=r+1; end loop;
  update pm_cups set status='live',played_rounds=r where id=c.id;
  for k in 0..r-1 loop insert into pm_cup_matches(cup_id,round,pos) select c.id,k,g from generate_series(0,(2^(r-1-k))::int-1) g; end loop;
  if c.p3>0 and r>1 then insert into pm_cup_matches(cup_id,round,pos) values(c.id,-1,0); end if;
  for i in 0..(2^(r-1))::int-1 loop update pm_cup_matches set a=ps[i+1],b=ps[(2^(r-1))::int+i+1] where cup_id=c.id and round=0 and pos=i; end loop;
  for m in select * from pm_cup_matches where cup_id=c.id and round=0 and b is null loop perform pm_cup_through(m.id,m.a); end loop;
  if (z->>'n')::int>0 then perform pm_note(p_shop,'Queue closed for '||c.name||'. Refund: '||pm_naira((z->>'sum')::int)||' to '||(z->>'n')||' who had not finished a game',true); end if;
  perform pm_note(p_shop,'Draw made for '||c.name||' with '||n||' players');
  return 'The draw is made. Tap the winner of each game.';
end $$;

-- p_played is the number of games the screen showed, so a double tap cannot count twice.
create function pm_cup_win(p_shop bigint,p_match bigint,p_side text,p_played int) returns text language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); c pm_cups:=pm_cup(p_shop); m pm_cup_matches; w text; l text; mine int; his int; rn text;
begin
  if p_side is null or p_side not in ('a','b') then raise exception 'Choose the winner.'; end if;
  select * into m from pm_cup_matches where id=p_match and id=pm_cup_now(c.id);
  if m.id is null or m.sa+m.sb is distinct from p_played then raise exception 'The match has moved on. Check who is playing and try again.'; end if;
  insert into pm_cup_games(match_id,side) values(m.id,p_side);
  perform pm_cup_apply(m.id,p_side);
  select * into m from pm_cup_matches where id=m.id; select * into c from pm_cups where id=c.id;
  select name into w from pm_cup_players where id=case when p_side='a' then m.a else m.b end; select name into l from pm_cup_players where id=case when p_side='a' then m.b else m.a end;
  mine:=case when p_side='a' then m.sa else m.sb end; his:=case when p_side='a' then m.sb else m.sa end;
  rn:=pm_cup_round(m.round,c.played_rounds);
  perform pm_note(p_shop,c.name||', '||rn||case when m.w is null then ', game '||(m.sa+m.sb) else '' end||': '||w||' beat '||l||case when mine+his>1 and m.w is not null then ' '||mine||'–'||his else '' end);
  if m.w is null then return case when mine=his then 'Level at '||mine||'–'||his||'.' when mine>his then w||' leads '||mine||'–'||his||'.' else w||' pulls one back. '||l||' leads '||his||'–'||mine||'.' end; end if;
  return case when c.status='done' then w||' wins '||c.name||'!' when m.round=-1 then w||' takes third place.' when m.round=c.played_rounds-2 then w||' is in the final.' else w||' goes through.' end;
end $$;

-- Undo removes the last game and plays the rest again from the draw.
create function pm_cup_undo(p_shop bigint) returns text language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); c pm_cups:=pm_cup(p_shop); g record; m record;
begin
  if c.id is null or c.status not in ('live','done') then raise exception 'There is nothing to undo.'; end if;
  if cardinality(c.paid)>0 then raise exception 'A prize has been paid, so results are final.'; end if;
  if exists(select 1 from pm_entries where shop_id=p_shop and status in ('waiting','table')) then raise exception 'Regular play has started again, so results are final.'; end if;
  select x.id,x.side,k.a,k.b into g from pm_cup_games x join pm_cup_matches k on k.id=x.match_id where k.cup_id=c.id and not x.voided order by x.id desc limit 1;
  if g.id is null then raise exception 'There is nothing to undo.'; end if;
  update pm_cup_games set voided=true where id=g.id;
  update pm_cups set status='live' where id=c.id;
  update pm_cup_matches set sa=0,sb=0,w=null,a=case when round=0 then a end,b=case when round=0 then b end where cup_id=c.id;
  for m in select * from pm_cup_matches where cup_id=c.id and round=0 and b is null loop perform pm_cup_through(m.id,m.a); end loop;
  for m in select x.* from pm_cup_games x join pm_cup_matches k on k.id=x.match_id where k.cup_id=c.id and not x.voided order by x.id loop perform pm_cup_apply(m.match_id,m.side); end loop;
  perform pm_note(p_shop,'Undone in '||c.name||': '||(select name from pm_cup_players where id=case when g.side='a' then g.a else g.b end)||' beat '||(select name from pm_cup_players where id=case when g.side='a' then g.b else g.a end),true);
  return 'Last result undone. The owner can see this.';
end $$;

create function pm_cup_prize(p_shop bigint,p_place int) returns text language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); c pm_cups:=pm_cup(p_shop); amt int; who text;
begin
  if c.id is null or c.status<>'done' or p_place is null or p_place not between 1 and 3 then raise exception 'There is no prize to pay yet.'; end if;
  amt:=(array[c.p1,c.p2,c.p3])[p_place]; who:=pm_cup_json(p_shop)->'winners'->>(p_place-1);
  if p_place=any(c.paid) then raise exception 'That prize has already been paid.'; end if;
  if amt=0 or who is null then raise exception 'There is no prize for that place.'; end if;
  insert into pm_payments(shop_id,cup_id,kind,how,amount,by_user) values(p_shop,c.id,'prize','cash',-amt,auth.uid());
  update pm_cups set paid=paid||p_place where id=c.id;
  perform pm_note(p_shop,'Prize paid: '||pm_naira(amt)||' cash to '||who||', '||c.name);
  return who||' has been paid '||pm_naira(amt)||'.';
end $$;

create function pm_cup_close(p_shop bigint) returns text language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); c pm_cups:=pm_cup(p_shop); w json;
begin
  if c.id is null or c.status<>'done' then raise exception 'The final has not been played.'; end if;
  w:=pm_cup_json(p_shop)->'winners';
  if exists(select 1 from generate_series(1,3) i where (array[c.p1,c.p2,c.p3])[i]>0 and w->>(i-1) is not null and i<>all(c.paid)) then raise exception 'Pay all the prizes first.'; end if;
  update pm_cups set status='closed' where id=c.id;
  perform pm_note(p_shop,c.name||' closed. Winner: '||(w->>0));
  return 'Tournament closed.';
end $$;

-- ---------- changed from version 1 ----------
create or replace function pm_state(p_shop bigint) returns json language plpgsql stable security definer set search_path=public as $$
declare s pm_shops; g pm_games;
begin
  if not exists(select 1 from pm_staff where shop_id=p_shop and user_id=auth.uid()) then raise exception 'You do not have access to this.' using errcode='42501'; end if;
  select * into s from pm_shops where id=p_shop; select * into g from pm_last_game(p_shop);
  return json_build_object('price',s.price,'step',s.step,'priority',pm_priority_price(p_shop),'started',s.game_started,
    'cup',pm_cup_json(p_shop),'closing',pm_closing(p_shop),
    'table',(select coalesce(json_agg(json_build_object('id',id,'name',name,'wins',wins,'paid',paid) order by seated_at,id),'[]') from pm_entries where shop_id=p_shop and status='table'),
    'queue',(select coalesce(json_agg(json_build_object('id',id,'name',name,'kind',kind,'paid',paid) order by pos),'[]') from pm_queue(p_shop)),
    'undo',case when g.id is null then null else json_build_object('id',g.id,'winner',(select name from pm_entries where id=g.winner),'loser',(select name from pm_entries where id=g.loser)) end,
    'names',(select coalesce(json_agg(n),'[]') from (select max(name) n from pm_entries where shop_id=p_shop and joined_at>now()-interval '60 days' group by lower(name) order by max(joined_at) desc limit 150) x));
end $$;

create or replace function pm_join(p_shop bigint,p_name text,p_kind text,p_how text,p_amount int) returns text
language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); a int; e bigint; nm text:=btrim(regexp_replace(coalesce(p_name,''),'\s+',' ','g')); st text; ps bigint;
begin
  if (pm_cup(p_shop)).status='live' then raise exception 'There is no queue during a tournament.'; end if;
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

create or replace function pm_report(p_shop bigint,p_day date default null) returns json language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop,true); td date:=pm_day(s,now()); d date:=coalesce(p_day,td); f timestamptz; t timestamptz;
begin
  f:=(d::timestamp+make_interval(hours=>s.day_starts)) at time zone s.tz; t:=((d+1)::timestamp+make_interval(hours=>s.day_starts)) at time zone s.tz;
  return (select json_build_object('day',d,'today',td,'price',s.price,'step',s.step,
    'total',coalesce(sum(amount) filter(where kind<>'prize'),0),'cash',coalesce(sum(amount) filter(where how='cash' and kind<>'prize'),0),'transfer',coalesce(sum(amount) filter(where how='transfer'),0),
    'drawer',coalesce(sum(amount) filter(where how='cash'),0),'prizes',coalesce(-sum(amount) filter(where kind='prize'),0),'cup',coalesce(sum(amount) filter(where kind in ('cup','cup_refund')),0),
    'priority',coalesce(sum(extra),0),'refunds',coalesce(-sum(amount) filter(where kind in ('refund','cup_refund')),0),
    'games',(select count(*) from pm_games where shop_id=s.id and not voided and ended_at>=f and ended_at<t),
    'entries',(select coalesce(json_object_agg(status,n),'{}') from (select status,count(*) n from pm_entries where shop_id=s.id and joined_at>=f and joined_at<t group by status) x),
    'slow',(select coalesce(json_agg(json_build_object('at',g.ended_at,'w',w.name,'l',l.name,'min',round(extract(epoch from g.ended_at-g.started_at)/60)) order by g.id),'[]')
      from pm_games g join pm_entries w on w.id=g.winner join pm_entries l on l.id=g.loser where g.shop_id=s.id and not g.voided and g.ended_at>=f and g.ended_at<t and g.ended_at-g.started_at>interval '25 minutes'),
    'counts',(select coalesce(json_agg(json_build_object('at',c.at,'amount',c.amount,'expected',c.expected,'who',coalesce(st.name,'')) order by c.id desc),'[]') from pm_counts c left join pm_staff st on st.shop_id=c.shop_id and st.user_id=c.by_user where c.shop_id=s.id and c.at>=f and c.at<t),
    'week',(select json_agg(json_build_object('day',x::date,'total',(select coalesce(sum(amount),0) from pm_payments p where p.shop_id=s.id and p.kind<>'prize'
        and p.at>=(x::timestamp+make_interval(hours=>s.day_starts)) at time zone s.tz and p.at<(x::timestamp+make_interval(days=>1,hours=>s.day_starts)) at time zone s.tz)) order by x) from generate_series((d-6)::timestamp,d::timestamp,'1 day') x),
    'log',(select coalesce(json_agg(json_build_object('at',at,'who',who,'what',what,'flag',flag) order by id desc),'[]') from (select * from pm_log where shop_id=s.id and at>=f and at<t order by id desc limit 300) x))
  from pm_payments where shop_id=s.id and at>=f and at<t);
end $$;

create or replace function pm_public(p_slug text) returns json language sql stable security definer set search_path=public as $$
  select json_build_object('shop',s.name,'price',s.price,'priority',pm_priority_price(s.id),'cup',pm_cup_json(s.id),
    'table',(select coalesce(json_agg(json_build_object('name',name,'wins',wins) order by seated_at,id),'[]') from pm_entries where shop_id=s.id and status='table'),
    'queue',(select coalesce(json_agg(json_build_object('name',name,'kind',kind) order by pos),'[]') from pm_queue(s.id)),
    'minutes',(select greatest(1,coalesce(round(percentile_cont(0.5) within group(order by extract(epoch from ended_at-started_at)/60)),10)) from (select * from pm_games where shop_id=s.id and not voided order by id desc limit 30) g))
  from pm_shops s where s.slug=p_slug $$;

do $$ declare r record; begin
  for r in select p.oid::regprocedure f,p.proname n from pg_proc p where p.pronamespace='public'::regnamespace and p.proname like 'pm\_c%' loop
    execute format('revoke all on function %s from public, anon, authenticated',r.f);
    if r.n in ('pm_count_cash','pm_cup_save','pm_cup_cancel','pm_cup_join','pm_cup_refund','pm_cup_draw','pm_cup_win','pm_cup_undo','pm_cup_prize','pm_cup_close') then execute format('grant execute on function %s to authenticated',r.f); end if;
  end loop;
end $$;
