-- PoolMaster: results that can be printed, now or later. Run after 002.
-- Gives one tournament (the newest if p_cup is empty) and a list of all of them. Names and results only, no money.
create function pm_result(p_slug text,p_cup bigint default null) returns json language sql stable security definer set search_path=public as $$
  with c as (
    select c.*,s.name shop,s.tz from pm_cups c join pm_shops s on s.id=c.shop_id
    where s.slug=p_slug and c.status<>'cancelled' and (p_cup is null or c.id=p_cup) order by c.id desc limit 1),
  m as (
    select k.id,k.round,k.pos,a.name a,b.name b,k.sa,k.sb,case when k.w is null then null when k.w=k.a then 'a' else 'b' end w,
      (select max(g.at) from pm_cup_games g where g.match_id=k.id and not g.voided) at
    from c join pm_cup_matches k on k.cup_id=c.id left join pm_cup_players a on a.id=k.a left join pm_cup_players b on b.id=k.b)
  select json_build_object('shop',(select name from pm_shops where slug=p_slug),
    'all',(select coalesce(json_agg(json_build_object('id',x.id,'name',x.name,'at',x.created_at) order by x.id desc),'[]') from pm_cups x join pm_shops s on s.id=x.shop_id where s.slug=p_slug and x.status<>'cancelled'),
    'cup',(select json_build_object('id',c.id,'name',c.name,'status',c.status,'played',c.played_rounds,'wins',c.wins,'final_wins',c.final_wins,'now',pm_cup_now(c.id),
      'at',coalesce((select max(m.at) from m),c.created_at),
      'players',(select coalesce(json_agg(name order by id),'[]') from pm_cup_players p where p.cup_id=c.id and p.active),
      'matches',(select coalesce(json_agg(json_build_object('id',m.id,'round',m.round,'pos',m.pos,'a',m.a,'b',m.b,'sa',m.sa,'sb',m.sb,'w',m.w,'at',m.at) order by m.round,m.pos),'[]') from m)) from c)) $$;
revoke all on function pm_result(text,bigint) from public, anon, authenticated;
grant execute on function pm_result(text,bigint) to anon, authenticated;
