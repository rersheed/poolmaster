-- PoolMaster: draw again, as long as no result has been recorded. Run after 003.
create function pm_cup_shuffle(p_shop bigint) returns text language plpgsql security definer set search_path=public as $$
declare s pm_shops:=pm_enter(p_shop); c pm_cups:=pm_cup(p_shop); ps bigint[]; half int; i int; m record;
begin
  if c.id is null or c.status<>'live' then raise exception 'There is no draw to reshuffle.'; end if;
  if exists(select 1 from pm_cup_games g join pm_cup_matches k on k.id=g.match_id where k.cup_id=c.id and not g.voided) then raise exception 'Play has started, so the draw can no longer be changed.'; end if;
  select array_agg(id order by random()) into ps from pm_cup_players where cup_id=c.id and active;
  half:=(2^(c.played_rounds-1))::int;
  update pm_cup_matches set a=null,b=null,w=null,sa=0,sb=0 where cup_id=c.id;
  for i in 0..half-1 loop update pm_cup_matches set a=ps[i+1],b=ps[half+i+1] where cup_id=c.id and round=0 and pos=i; end loop;
  for m in select * from pm_cup_matches where cup_id=c.id and round=0 and b is null loop perform pm_cup_through(m.id,m.a); end loop;
  perform pm_note(p_shop,'Draw reshuffled for '||c.name,true);
  return 'The draw has been reshuffled.';
end $$;
revoke all on function pm_cup_shuffle(bigint) from public, anon, authenticated;
grant execute on function pm_cup_shuffle(bigint) to authenticated;
