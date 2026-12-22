-- Yönetici: bir oyuncu adına tahmin girme ya da düzeltme (yönetim paneli → "Oyuncu adına tahmin").
-- Kapanış saatine bakmaz; oyuncunun tek seferlik değiştirme hakkına ve "değiştirildi" işaretine dokunmaz.
-- Her değişiklik pred_audit.sql tetikleyicisiyle prediction_audit'e api_path=/rpc/admin_set_prediction olarak düşer.
-- Tekrar çalıştırılabilir.
create or replace function admin_set_prediction(p_admin text, p_match text, p_player uuid, p_h int, p_a int)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare oh int; oa int; had boolean;
begin
  if not admin_ok(p_admin) then return jsonb_build_object('ok', false, 'error', 'wrong_admin'); end if;
  if p_h is null or p_a is null or p_h not between 0 and 30 or p_a not between 0 and 30 then
    return jsonb_build_object('ok', false, 'error', 'bad_score');
  end if;
  if not exists (select 1 from matches where id = p_match) then return jsonb_build_object('ok', false, 'error', 'no_match'); end if;
  if not exists (select 1 from players where id = p_player) then return jsonb_build_object('ok', false, 'error', 'no_player'); end if;
  select h, a into oh, oa from predictions where match_id = p_match and player_id = p_player;
  had := found;
  insert into predictions (match_id, player_id, h, a) values (p_match, p_player, p_h, p_a)
  on conflict (match_id, player_id) do update set h = excluded.h, a = excluded.a;
  return jsonb_build_object('ok', true, 'had', had, 'prev_h', oh, 'prev_a', oa);
end $$;

revoke execute on function admin_set_prediction(text, text, uuid, int, int) from public;
grant execute on function admin_set_prediction(text, text, uuid, int, int) to anon, authenticated;
