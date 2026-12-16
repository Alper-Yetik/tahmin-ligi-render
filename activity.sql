-- Oyuncu aktivitesi: kim ne kadar zaman geçirmiş, şu an sitede mi (sadece yönetici görür).
-- members.sql'den sonra çalıştır. Tekrar çalıştırılabilir.
-- Site, giriş yapmış oyuncu için dakikada bir activity_ping çağırır (sayfa önde mi arka planda mı).
-- Önde geçen süre günlük toplanır (player_activity). Telefonda arka plana alınan sayfa çalışmaz,
-- bu yüzden telefonda "arka planda" durumu kısa sürer; bilgisayarda sekme açık kaldıkça görünür.

create table if not exists player_presence (
  player_id uuid primary key references players(id) on delete cascade,
  last_ping timestamptz not null,
  last_active timestamptz,
  visible boolean not null default false,
  device text,
  session_start timestamptz
);
alter table player_presence enable row level security;
revoke all on player_presence from anon, authenticated;

create table if not exists player_activity (
  player_id uuid not null references players(id) on delete cascade,
  day date not null,
  seconds int not null default 0,
  primary key (player_id, day)
);
alter table player_activity enable row level security;
revoke all on player_activity from anon, authenticated;

create or replace function activity_ping(p_token text, p_visible boolean, p_device text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  pid uuid := session_player(p_token);
  prev player_presence%rowtype;
  add_s int := 0;
  d date := (now() at time zone 'Europe/Istanbul')::date;
  dev text := left(nullif(btrim(coalesce(p_device, '')), ''), 20);
begin
  if pid is null then return jsonb_build_object('ok', false, 'error', 'not_logged_in'); end if;
  select * into prev from player_presence where player_id = pid;
  -- Önceki bildirimde sayfa öndeyse aradaki süre aktif sayılır (en fazla 90 sn: kopma/uyku boşlukları sayılmaz).
  if found and prev.visible then
    add_s := least(90, greatest(0, floor(extract(epoch from now() - prev.last_ping))::int));
  end if;
  insert into player_presence (player_id, last_ping, last_active, visible, device, session_start)
  values (pid, now(), case when p_visible then now() end, coalesce(p_visible, false), dev, now())
  on conflict (player_id) do update set
    last_ping = now(),
    visible = coalesce(p_visible, false),
    last_active = case when p_visible then now() else player_presence.last_active end,
    device = coalesce(excluded.device, player_presence.device),
    session_start = case when player_presence.last_ping < now() - interval '5 minutes' then now() else player_presence.session_start end;
  if add_s > 0 then
    insert into player_activity (player_id, day, seconds) values (pid, d, add_s)
    on conflict (player_id, day) do update set seconds = player_activity.seconds + excluded.seconds;
  end if;
  return jsonb_build_object('ok', true);
end $$;
grant execute on function activity_ping(text, boolean, text) to anon, authenticated;

-- Yönetici: her oyuncunun durumu ve süreleri (saniye). now sunucu saatidir (telefon saati yanlış olabilir).
create or replace function admin_activity(p_admin text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare d date := (now() at time zone 'Europe/Istanbul')::date;
begin
  if not admin_ok(p_admin) then return jsonb_build_object('ok', false, 'error', 'wrong_admin'); end if;
  return jsonb_build_object('ok', true, 'now', now(), 'players', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id, 'nick', p.nick,
      'last_ping', pr.last_ping, 'last_active', pr.last_active, 'visible', coalesce(pr.visible, false),
      'device', pr.device, 'session_start', pr.session_start,
      'today', coalesce((select a.seconds from player_activity a where a.player_id = p.id and a.day = d), 0),
      'week', coalesce((select sum(a.seconds) from player_activity a where a.player_id = p.id and a.day > d - 7), 0),
      'total', coalesce((select sum(a.seconds) from player_activity a where a.player_id = p.id), 0))
      order by pr.last_ping desc nulls last, lower(p.nick))
    from players p left join player_presence pr on pr.player_id = p.id), '[]'::jsonb));
end $$;
grant execute on function admin_activity(text) to anon, authenticated;
