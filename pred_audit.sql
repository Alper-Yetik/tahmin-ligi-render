-- Tahmin denetim kaydı: tahminlere yapılan her ekleme, değiştirme ve silme ile reddedilen kayıt denemeleri
-- kalıcı olarak saklanır. "Tahminim silinmiş" gibi şikâyetlerde günlüklerin 24 saatlik sınırı olmadan bakılır.
-- pred_edit.sql ve pred_hidden.sql'den sonra çalıştır. Tekrar çalıştırılabilir. Siteye dokunmaz.
-- Tablolar tarayıcıdan okunamaz, sadece Supabase SQL Editor'den bakılır (README: "Tahminim kayboldu denirse nasıl bakılır").

-- ---------- 1) Değişiklik kaydı: predictions tablosundaki her satır değişikliği ----------
-- Yabancı anahtar yok: maç ya da oyuncu silinse de kayıt kalır.
-- api_path: istek siteden (PostgREST) geldiyse yolu, örn. /rpc/submit_prediction. Boşsa değişiklik Supabase panelinden
-- ya da SQL Editor'den yapılmıştır. db_user: oturum kullanıcısı (site için "authenticator", panel için "postgres" vb.).
create table if not exists prediction_audit (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  action text not null check (action in ('insert', 'update', 'delete')),
  match_id text not null,
  player_id uuid not null,
  nick text,
  old_h int, old_a int,
  new_h int, new_a int,
  api_path text,
  db_user text not null default session_user
);
create index if not exists prediction_audit_match on prediction_audit (match_id, player_id);
create index if not exists prediction_audit_at on prediction_audit (at desc);
alter table prediction_audit enable row level security;
revoke all on prediction_audit from anon, authenticated;

create or replace function predictions_audit_fn()
returns trigger language plpgsql security definer set search_path = public, extensions as $$
declare
  path text := nullif(current_setting('request.path', true), '');
  pid uuid := coalesce(new.player_id, old.player_id);
  nm text := (select nick from players where id = coalesce(new.player_id, old.player_id));
begin
  if tg_op = 'INSERT' then
    insert into prediction_audit (action, match_id, player_id, nick, new_h, new_a, api_path)
    values ('insert', new.match_id, pid, nm, new.h, new.a, path);
    return new;
  elsif tg_op = 'UPDATE' then
    insert into prediction_audit (action, match_id, player_id, nick, old_h, old_a, new_h, new_a, api_path)
    values ('update', new.match_id, pid, nm, old.h, old.a, new.h, new.a, path);
    return new;
  else
    insert into prediction_audit (action, match_id, player_id, nick, old_h, old_a, api_path)
    values ('delete', old.match_id, pid, nm, old.h, old.a, path);
    return old;
  end if;
end $$;
revoke execute on function predictions_audit_fn() from public, anon, authenticated;

drop trigger if exists predictions_audit on predictions;
create trigger predictions_audit after insert or update or delete on predictions
  for each row execute function predictions_audit_fn();

-- ---------- 2) Reddedilen kayıt denemeleri ----------
-- submit_prediction ve change_prediction'ın asıl gövdesi *_core adıyla saklanır, önüne sadece kayıt tutan ince bir
-- fonksiyon konur. Davranış ve dönüş değeri aynıdır; ok=false dönen her çağrı (closed, not_logged_in,
-- already_predicted, already_edited...) prediction_attempts'e yazılır. Başarılı olanlar zaten prediction_audit'te.
-- Not: Asıl fonksiyon hata fırlatırsa (beklenmeyen bir veritabanı hatası) deneme kaydı da geri alınır.
create table if not exists prediction_attempts (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  fn text not null,
  player_id uuid,
  nick text,
  match_id text,
  h int, a int,
  error text not null
);
create index if not exists prediction_attempts_at on prediction_attempts (at desc);
alter table prediction_attempts enable row level security;
revoke all on prediction_attempts from anon, authenticated;

-- Asıl fonksiyonları bir kez yeniden adlandır (ikinci çalıştırmada atlanır).
do $$
begin
  if to_regprocedure('public.submit_prediction_core(text, text, integer, integer)') is null then
    alter function submit_prediction(text, text, integer, integer) rename to submit_prediction_core;
  end if;
  if to_regprocedure('public.change_prediction_core(text, text, integer, integer)') is null then
    alter function change_prediction(text, text, integer, integer) rename to change_prediction_core;
  end if;
end $$;
-- Tarayıcı asıl fonksiyonları doğrudan çağıramasın (kayıt atlanmasın).
revoke execute on function submit_prediction_core(text, text, integer, integer) from public, anon, authenticated;
revoke execute on function change_prediction_core(text, text, integer, integer) from public, anon, authenticated;

create or replace function submit_prediction(p_token text, p_match text, p_h int, p_a int)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare r jsonb; pid uuid;
begin
  r := submit_prediction_core(p_token, p_match, p_h, p_a);
  if coalesce((r->>'ok')::boolean, false) is not true then
    pid := session_player(p_token);
    insert into prediction_attempts (fn, player_id, nick, match_id, h, a, error)
    values ('submit_prediction', pid, (select nick from players where id = pid), p_match, p_h, p_a, coalesce(r->>'error', '?'));
  end if;
  return r;
end $$;

create or replace function change_prediction(p_token text, p_match text, p_h int, p_a int)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare r jsonb; pid uuid;
begin
  r := change_prediction_core(p_token, p_match, p_h, p_a);
  if coalesce((r->>'ok')::boolean, false) is not true then
    pid := session_player(p_token);
    insert into prediction_attempts (fn, player_id, nick, match_id, h, a, error)
    values ('change_prediction', pid, (select nick from players where id = pid), p_match, p_h, p_a, coalesce(r->>'error', '?'));
  end if;
  return r;
end $$;

grant execute on function submit_prediction(text, text, integer, integer) to anon, authenticated;
grant execute on function change_prediction(text, text, integer, integer) to anon, authenticated;

notify pgrst, 'reload schema';
