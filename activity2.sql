-- Aktivite 2: saniye hassasiyetinde "aktif süre" ve "açık kalan süre" ayrımı. activity.sql'den sonra çalıştır. Tekrar çalıştırılabilir.
-- Aktif: sayfa ekranda önde, pencere seçili ve son 2 dakikada dokunma/kaydırma/klavye/fare hareketi var.
-- Açık: sayfa herhangi bir durumda açık ve çalışıyor (arka plandaki sekme dahil; telefonda arka plana alınan sayfa durur, sayılmaz).
-- Süreyi tarayıcı ölçer ve activity_ping2 ile gönderir; sunucu son bildirimden bu yana geçen gerçek süreden
-- fazlasını kabul etmez (geçen süre + 10 sn tolerans).

alter table player_activity add column if not exists open_seconds int not null default 0;
update player_activity set open_seconds = seconds where open_seconds < seconds;
alter table player_presence add column if not exists state text;

create or replace function activity_ping2(p_token text, p_state text, p_active int, p_open int, p_device text default null)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare
  pid uuid := session_player(p_token);
  prev player_presence%rowtype;
  had boolean;
  cap int; o int; a int;
  st text := case when p_state in ('active', 'idle', 'hidden') then p_state else 'hidden' end;
  d date := (now() at time zone 'Europe/Istanbul')::date;
  dev text := left(nullif(btrim(coalesce(p_device, '')), ''), 20);
begin
  if pid is null then return jsonb_build_object('ok', false, 'error', 'not_logged_in'); end if;
  select * into prev from player_presence where player_id = pid;
  had := found;
  cap := case when had then least(900, greatest(0, floor(extract(epoch from now() - prev.last_ping))::int) + 10) else 130 end;
  o := least(greatest(coalesce(p_open, 0), 0), cap);
  a := least(greatest(coalesce(p_active, 0), 0), o);
  insert into player_presence (player_id, last_ping, last_active, visible, state, device, session_start)
  values (pid, now(), case when st = 'active' then now() end, st <> 'hidden', st, dev, now())
  on conflict (player_id) do update set
    last_ping = now(),
    visible = excluded.visible,
    state = excluded.state,
    last_active = case when excluded.state = 'active' then now() else player_presence.last_active end,
    device = coalesce(excluded.device, player_presence.device),
    session_start = case when player_presence.last_ping < now() - interval '5 minutes' then now() else player_presence.session_start end;
  if o > 0 then
    insert into player_activity (player_id, day, seconds, open_seconds) values (pid, d, a, o)
    on conflict (player_id, day) do update set
      seconds = player_activity.seconds + excluded.seconds,
      open_seconds = player_activity.open_seconds + excluded.open_seconds;
  end if;
  return jsonb_build_object('ok', true, 'active', a, 'open', o);
end $$;
grant execute on function activity_ping2(text, text, int, int, text) to anon, authenticated;

-- Eski sürüm (sayfasını yenilememiş oyuncular için): önde geçen süreyi hem aktif hem açık sayar.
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
  if found and prev.visible then
    add_s := least(90, greatest(0, floor(extract(epoch from now() - prev.last_ping))::int));
  end if;
  insert into player_presence (player_id, last_ping, last_active, visible, state, device, session_start)
  values (pid, now(), case when p_visible then now() end, coalesce(p_visible, false),
          case when p_visible then 'active' else 'hidden' end, dev, now())
  on conflict (player_id) do update set
    last_ping = now(),
    visible = excluded.visible,
    state = excluded.state,
    last_active = case when p_visible then now() else player_presence.last_active end,
    device = coalesce(excluded.device, player_presence.device),
    session_start = case when player_presence.last_ping < now() - interval '5 minutes' then now() else player_presence.session_start end;
  if add_s > 0 then
    insert into player_activity (player_id, day, seconds, open_seconds) values (pid, d, add_s, add_s)
    on conflict (player_id, day) do update set
      seconds = player_activity.seconds + excluded.seconds,
      open_seconds = player_activity.open_seconds + excluded.open_seconds;
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function admin_activity(p_admin text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare d date := (now() at time zone 'Europe/Istanbul')::date;
begin
  if not admin_ok(p_admin) then return jsonb_build_object('ok', false, 'error', 'wrong_admin'); end if;
  return jsonb_build_object('ok', true, 'now', now(), 'players', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id, 'nick', p.nick,
      'last_ping', pr.last_ping, 'last_active', pr.last_active, 'visible', coalesce(pr.visible, false),
      'state', pr.state, 'device', pr.device, 'session_start', pr.session_start,
      'today', coalesce(t.s, 0), 'today_open', coalesce(t.o, 0),
      'week', coalesce(w.s, 0), 'week_open', coalesce(w.o, 0),
      'total', coalesce(a.s, 0), 'total_open', coalesce(a.o, 0))
      order by pr.last_ping desc nulls last, lower(p.nick))
    from players p
    left join player_presence pr on pr.player_id = p.id
    left join lateral (select sum(x.seconds) s, sum(x.open_seconds) o from player_activity x where x.player_id = p.id and x.day = d) t on true
    left join lateral (select sum(x.seconds) s, sum(x.open_seconds) o from player_activity x where x.player_id = p.id and x.day > d - 7) w on true
    left join lateral (select sum(x.seconds) s, sum(x.open_seconds) o from player_activity x where x.player_id = p.id) a on true
  ), '[]'::jsonb));
end $$;
grant execute on function admin_activity(text) to anon, authenticated;
