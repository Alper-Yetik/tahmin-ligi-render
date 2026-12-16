#!/usr/bin/env python3
"""Ziraat Türkiye Kupası: Fenerbahçe, Galatasaray ve Beşiktaş'ın kupa maçlarını ve sonuçlarını TFF'den alır.

ESPN'de Türkiye Kupası olmadığı için kaynak TFF'nin "Fikstür ve Sonuçlar" sayfası (pageID=598).
- Yeni kupa maçlarını (tarihi ve saati belli olanları) ekler, saati değişen oynanmamış maçı günceller.
- Biten maçın skorunu yazar. TFF'de skor sütunu 90 dakikanın sonucudur; uzatma ve penaltı ayrı yazılır
  ve sayılmaz (sitenin kuralı: 90 dakika + uzatma, penaltılar sayılmaz). Skor sadece boş skora yazılır
  (bot_set_result), girilmiş skoru değiştirmez.

Aynı klasördeki config.json kullanılır (bot.py ile aynı).

Kullanım:
  python3 sync_cup.py             normal çalışma (cron: 30 dakikada bir)
  python3 sync_cup.py --dry-run   ne yapacağını yazar, hiçbir şey değiştirmez
"""
import datetime
import html
import json
import os
import re
import sys
import unicodedata
import urllib.parse
import urllib.request

BASE = os.path.dirname(os.path.abspath(__file__))
LOG_FILE = os.path.join(BASE, "cup.log")
TFF = "https://www.tff.org/default.aspx?pageID=598"
COMP = "Türkiye Kupası"
TR = datetime.timezone(datetime.timedelta(hours=3))
# TFF kulüp kimliği -> (site anahtarı, sitedeki ad)
CLUBS = {"3592": ("fb", "Fenerbahçe"), "3604": ("gs", "Galatasaray"), "3590": ("bjk", "Beşiktaş")}
RESULT_AFTER = datetime.timedelta(hours=3)  # başlama saatinden bu kadar sonra skor kesin sayılır (uzatma + penaltı payı)
MONTHS = {"ocak": 1, "subat": 2, "mart": 3, "nisan": 4, "mayis": 5, "haziran": 6, "temmuz": 7,
          "agustos": 8, "eylul": 9, "ekim": 10, "kasim": 11, "aralik": 12}
# TFF'deki sponsorlu/uzun adlarda bu kelime geçiyorsa sitedeki (ESPN'den gelen) ad kullanılır: logo ve eşleşme tutsun.
KNOWN = [("konyaspor", "Konyaspor"), ("alanyaspor", "Alanyaspor"), ("rizespor", "Çaykur Rizespor"),
         ("karagumruk", "Fatih Karagümrük"), ("kasimpasa", "Kasımpaşa"), ("basaksehir", "İstanbul Başakşehir"),
         ("samsunspor", "Samsunspor"), ("genclerbirligi", "Gençlerbirliği"), ("goztepe", "Göztepe"),
         ("trabzonspor", "Trabzonspor"), ("kocaelispor", "Kocaelispor"), ("gaziantep futbol", "Gaziantep FK"),
         ("eyupspor", "Eyüpspor"), ("antalyaspor", "Antalyaspor"), ("corum fk", "Çorum FK"),
         ("amed sportif", "Amed SFK"), ("erzurumspor", "Erzurum BB"), ("kayserispor", "Kayserispor"),
         ("sivasspor", "Sivasspor"), ("hatayspor", "Hatayspor"), ("bodrum fk", "Bodrum FK"),
         ("adana demirspor", "Adana Demirspor"), ("ankaragucu", "MKE Ankaragücü"), ("sakaryaspor", "Sakaryaspor"),
         ("bursaspor", "Bursaspor"), ("umraniyespor", "Ümraniyespor"), ("pendikspor", "Pendikspor"),
         ("keciorengucu", "Keçiörengücü"), ("manisa", "Manisa FK"), ("bandirma", "Bandırmaspor")]


def log(msg):
    try:
        if os.path.exists(LOG_FILE) and os.path.getsize(LOG_FILE) > 200_000:
            os.replace(LOG_FILE, LOG_FILE + ".old")
        with open(LOG_FILE, "a", encoding="utf-8") as f:
            f.write(datetime.datetime.now().isoformat(timespec="seconds") + " " + msg + "\n")
    except OSError:
        pass


def norm(s):
    s = (s or "").replace("ı", "i").replace("İ", "i").replace("I", "i")
    s = unicodedata.normalize("NFKD", s)
    s = "".join(c for c in s if not unicodedata.combining(c))
    return re.sub(r"[^a-z0-9]+", " ", s.lower()).strip()


def tr_title(s):
    """'ERZİNCAN FUTBOL YATIRIMLARI A.Ş.' -> 'Erzincan Futbol Yatırımları' (Türkçe büyük/küçük harf kurallarıyla)."""
    s = re.sub(r"\s+A\.?\s?Ş\.?$", "", s.strip())
    low = s.replace("I", "ı").replace("İ", "i").lower()
    words = []
    for w in low.split():
        if w in ("fk", "sk", "sfk", "bb"):
            words.append(w.upper())
        else:
            first = {"i": "İ", "ı": "I"}.get(w[0], w[0].upper())
            words.append(first + w[1:])
    return " ".join(words)


def site_name(tff_name):
    n = norm(tff_name)
    for key, name in KNOWN:
        if key in n:
            return name
    return tr_title(tff_name)


def load_config():
    with open(os.path.join(BASE, "config.json"), encoding="utf-8") as f:
        cfg = json.load(f)
    for k in ("supabase_url", "supabase_key", "bot_secret"):
        if not cfg.get(k) or "BURAYA" in cfg[k]:
            raise SystemExit("config.json içinde '%s' doldurulmamış." % k)
    cfg["supabase_url"] = cfg["supabase_url"].rstrip("/")
    return cfg


def http_json(url, payload=None, headers=None):
    h = dict(headers or {})
    data = None
    if payload is not None:
        data = json.dumps(payload).encode("utf-8")
        h["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=data, headers=h, method="POST" if data is not None else "GET")
    with urllib.request.urlopen(req, timeout=25) as r:
        return json.loads(r.read().decode("utf-8") or "null")


def fetch_tff():
    req = urllib.request.Request(TFF, headers={"User-Agent": "Mozilla/5.0 (X11; Linux aarch64) TahminLigi/1.0"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.read().decode(r.headers.get_content_charset() or "windows-1254", "replace")


ROW = re.compile(
    r'_lblTarih">([^<]*)</span>.*?_lblTakim1"[^>]*kulupID=(\d+)">([^<]*)</a>'
    r'.*?_lblSkor"[^>]*>(.*?)</a>.*?_lblTakim2"[^>]*kulupID=(\d+)">([^<]*)</a>', re.S)  # skor bazen <b>..</b> içinde


def parse_date(s):
    """'22 Aralık 2026 20:30' -> UTC datetime; saat yoksa None."""
    m = re.match(r"\s*(\d{1,2})\s+(\S+)\s+(\d{4})\s+(\d{1,2}):(\d{2})", s)
    if not m:
        return None
    mon = MONTHS.get(norm(m.group(2)))
    if not mon:
        return None
    local = datetime.datetime(int(m.group(3)), mon, int(m.group(1)), int(m.group(4)), int(m.group(5)), tzinfo=TR)
    return local.astimezone(datetime.timezone.utc)


def parse_rows(page):
    """Sadece bizim üç takımın maçları: dict(kick, home, away, hs, as_, club)."""
    out = []
    for date_s, id1, n1, score, id2, n2 in ROW.findall(page):
        if id1 not in CLUBS and id2 not in CLUBS:
            continue
        kick = parse_date(html.unescape(date_s))
        if not kick:
            continue
        home = CLUBS[id1][1] if id1 in CLUBS else site_name(html.unescape(n1))
        away = CLUBS[id2][1] if id2 in CLUBS else site_name(html.unescape(n2))
        sm = re.fullmatch(r"\s*(\d+)\s*-\s*(\d+)\s*", html.unescape(re.sub(r"<[^>]+>", "", score)))
        out.append({"kick": kick, "home": home, "away": away, "club": CLUBS[id1 if id1 in CLUBS else id2][0],
                    "hs": int(sm.group(1)) if sm else None, "as_": int(sm.group(2)) if sm else None})
    return out


def is_ours(name):
    return any(norm(name) == norm(label) for _key, label in CLUBS.values())


def parse_utc(s):
    return datetime.datetime.fromisoformat(s.replace("Z", "+00:00")).astimezone(datetime.timezone.utc)


def main():
    dry = "--dry-run" in sys.argv
    cfg = load_config()
    sb = {"apikey": cfg["supabase_key"]}
    now = datetime.datetime.now(datetime.timezone.utc)

    try:
        rows = parse_rows(fetch_tff())
    except Exception as e:
        log("TFF okunamadı: %s" % type(e).__name__)
        print("TFF okunamadı: %s" % e)
        return
    if not rows:
        log("TFF sayfasında bizim takımların kupa maçı bulunamadı (sayfa düzeni değişmiş olabilir)")
        print("TFF sayfasında maç bulunamadı")
        return

    existing = http_json(cfg["supabase_url"] + "/rest/v1/matches?select=*&comp=eq." + urllib.parse.quote(COMP), headers=sb)
    ids = {m["id"] for m in http_json(cfg["supabase_url"] + "/rest/v1/matches?select=id", headers=sb)}
    added = changed = results = 0

    for r in rows:
        # Aynı maç: aynı ev sahibi ve deplasman (adlar sadeleştirilip karşılaştırılır), aynı sezon (±200 gün).
        same = [m for m in existing if norm(m["home"]) == norm(r["home"]) and norm(m["away"]) == norm(r["away"])
                and abs((parse_utc(m["kickoff"]) - r["kick"]).days) < 200]
        same.sort(key=lambda m: abs((parse_utc(m["kickoff"]) - r["kick"]).total_seconds()))
        m = same[0] if same else None
        label = "%s - %s (%s)" % (r["home"], r["away"], r["kick"].astimezone(TR).strftime("%d.%m.%Y %H:%M TSİ"))

        if m is None:
            if r["hs"] is not None or r["kick"] <= now:
                continue  # geçmiş maçları sonradan ekleme
            other = r["away"] if is_ours(r["home"]) else r["home"]
            slug = norm(other).replace(" ", "")[:20] or "mac"
            mid = "%s-%s-%s" % (r["club"], r["kick"].astimezone(TR).strftime("%Y%m%d"), slug)
            n = 2
            while mid in ids:
                mid = "%s-%s-%s-%d" % (r["club"], r["kick"].astimezone(TR).strftime("%Y%m%d"), slug, n)
                n += 1
            ids.add(mid)
            print("eklenecek: %s | %s" % (mid, label))
            log("eklenecek: %s | %s" % (mid, label))
            if not dry:
                res = http_json(cfg["supabase_url"] + "/rest/v1/rpc/bot_upsert_match", {
                    "p_secret": cfg["bot_secret"], "p_id": mid, "p_home": r["home"], "p_away": r["away"],
                    "p_comp": COMP, "p_kickoff": r["kick"].isoformat()}, sb)
                if not (res and res.get("ok")):
                    log("ekleme reddedildi: %s" % res)
                    continue
            added += 1
            continue

        old = parse_utc(m["kickoff"])
        no_score = m.get("home_score") is None and m.get("away_score") is None
        if old != r["kick"] and no_score and old > now and r["kick"] > now:
            msg = "saat güncellendi: %s  %s -> %s" % (m["id"], old.isoformat(), r["kick"].isoformat())
            print(msg)
            log(msg)
            if not dry:
                res = http_json(cfg["supabase_url"] + "/rest/v1/rpc/bot_upsert_match", {
                    "p_secret": cfg["bot_secret"], "p_id": m["id"], "p_home": m["home"], "p_away": m["away"],
                    "p_comp": m["comp"], "p_kickoff": r["kick"].isoformat()}, sb)
                if not (res and res.get("ok")):
                    log("güncelleme reddedildi: %s" % res)
            changed += 1
            continue

        if no_score and r["hs"] is not None and now >= old + RESULT_AFTER:
            msg = "sonuç: %s %d-%d" % (m["id"], r["hs"], r["as_"])
            print(msg)
            log(msg)
            if not dry:
                res = http_json(cfg["supabase_url"] + "/rest/v1/rpc/bot_set_result", {
                    "p_secret": cfg["bot_secret"], "p_id": m["id"], "p_hs": r["hs"], "p_as": r["as_"]}, sb)
                if not (res and res.get("ok")):
                    log("sonuç reddedildi: %s %s" % (m["id"], res))
                    continue
            results += 1

    summary = "%s: %d kupa maçı eklendi, %d saati güncellendi, %d sonuç yazıldı" % (
        "DENEME" if dry else "tamam", added, changed, results)
    print(summary)
    if added or changed or results or dry:
        log(summary)


if __name__ == "__main__":
    try:
        main()
    except SystemExit:
        raise
    except Exception as e:
        log("beklenmeyen hata: %s: %s" % (type(e).__name__, e))
        raise
