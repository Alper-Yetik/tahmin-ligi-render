# Üçlü Tahmin Ligi

Arkadaşlar arasında Fenerbahçe, Galatasaray ve Beşiktaş maçlarının (lig ve Avrupa) skor tahmini oyunu. Herkes adını yazıp tahmin girer, sonuçlar girilince puanlanır ve sıralama güncellenir.

Canlı site: https://tahmin-ligi-render.onrender.com/

## Nasıl çalışır

- **Üyelik: kullanıcı adı + şifre.** Tahmin girmek ve sohbet için giriş yapmak gerekir (bkz. "Üyelik"). Misafirler maçları, tahminleri, sıralamayı ve sohbeti okuyabilir ama yazamaz.
- **Her maça tek tahmin.** Kaydedilince kilitlenir; her tahmin yalnızca **1 kez** değiştirilebilir ("Değiştir" düğmesi, farklı bir skor gerekir; hak kullanılınca bir daha değiştirilemez). Silinemez (yönetici hariç). Kapanış kuralı aynı: maça 5 saat kala hem girilemez hem değiştirilemez. Telegram hatırlatmaları değişmez. Değiştirilen tahminde kartta eski skor üstü çizili gösterilir ("~~1-0~~ → 3-0"). Kurulum: `pred_edit.sql`.
- **Tahminler kapanışa kadar gizli.** Kimlerin tahmin girdiği hemen görünür (kutucukta 🔒), ama skorlar tahmin kapanışına (maça 5 saat kala) kadar başkalarından gizlenir; kapanınca herkese açılır. Tahminini değiştiren kişinin kutucuğunda kilitliyken de ✎ görünür (eski ve yeni skor kapanışa kadar gizli). Kendi tahminini her zaman görürsün. Gizliyken de emoji tepkisi bırakılabilir ve tahmin sohbette alıntılanabilir (alıntıda skor yerine 🔒 görünür, kapanınca skor açılır). Bu sunucu tarafında uygulanır: `predictions` tablosu herkese kapalıdır, site `predictions_public` görünümünü (kapanışa kadar skorlar boş) ve kendi tahminlerin için `my_predictions` fonksiyonunu kullanır; sohbetteki tahmin alıntıları da kapanışa kadar gizlidir. Kurulum: `pred_hidden.sql` (1. ve 2. bölüm, siteyi yayınladıktan sonra 3. bölümdeki `revoke` satırı).
- **Maçtan 5 saat önce kapanır.** Örneğin 20:00'de başlayan maça 15:00'e kadar tahmin girilir. Kural veritabanında uygulanır, tarayıcıdan atlatılamaz.
- **Herkesin tahmini maç kartında görünür.**
- **Maçlar sekmesi:** Canlı maçlar en üstte durur, altında **Oynanacak** ve **Oynanan** yan yana iki sekme vardır (parantez içinde maç sayısı). Biten maçta skorun altında **MS** (maç sonu) yazar.
- **Saatler Türkiye saatidir (TSİ).**

### Puanlama

| Durum | Puan |
|---|---|
| Skoru tam bildin | 5 |
| Galibi ve gol farkını bildin veya beraberliği bildin | 3 |
| Galibi bildin ama gol farkı yanlış | 2 |
| Yanlış | 0 |

**Beraberlikte** gol farkı her zaman 0 olduğu için, beraberliği bilen her tahmin (skor farklı olsa bile) 3 puan alır. 2 puanlık durum sadece galibiyet sonuçlarında vardır.

Skor 90 dakika + uzatma sonucudur, penaltılar sayılmaz.

| Gerçek skor | Tahmin | Puan | Neden |
|---|---|---|---|
| 2-1 | 2-1 | 5 | Skor tam |
| 2-1 | 3-2 veya 1-0 | 3 | Galip ve 1 gol farkı doğru |
| 2-1 | 3-0 | 2 | Galip doğru, fark yanlış (3 gol) |
| 2-1 | 1-1 veya 0-1 | 0 | Galip yanlış |
| 2-2 | 2-2 | 5 | Skor tam |
| 2-2 | 1-1 veya 0-0 | 3 | Beraberlik doğru, fark (0) doğru |
| 2-2 | 2-1 | 0 | Beraberlik tahmin edilmemiş |

## Mimari

```
Tarayıcı (index.html)  ──►  Supabase (Postgres + REST)  ◄──  Raspberry Pi (Python betikleri)
        ▲                                                         │
   Render (statik site)                                           ├─ bot.py (Telegram, sürekli servis)
                                                                  ├─ sync_fixtures.py (yeni maçlar, saatlik)
                                                                  ├─ live_scores.py (canlı skor, gol/kart olayları, kesin skor; sürekli servis)
                                                                  ├─ sync_standings.py (puan durumları, canlı, sürekli servis)
                                                                  └─ update_scores.py (uzatmalı/penaltılı maçların skoru, 2 dk'da bir)
```

| Parça | Ne yapar | Nerede |
|---|---|---|
| `index.html`, `config.js` | Site (tek sayfa, derleme yok) | Render (GitHub'dan otomatik yayın) |
| `schema.sql`, `seed.sql`, `bot.sql`, `telegram.sql` | Veritabanı tabloları, kurallar, fonksiyonlar, ilk maçlar | Supabase |
| `telegram-bot/bot.py` | Telegram: oyuncuyu bağlar, tahmin girmeyenlere hatırlatma atar | Raspberry Pi (systemd servisi) |
| `telegram-bot/sync_fixtures.py` | ESPN'den yeni maçları ekler | Raspberry Pi (cron) |
| `telegram-bot/sync_cup.py` | Türkiye Kupası maçlarını ve sonuçlarını TFF'den alır (ESPN'de kupa yok) | Raspberry Pi (cron, 30 dk) |
| `telegram-bot/live_scores.py` | Sürmekte olan maçların canlı skorunu, gol/kart olaylarını yazar, maç bitince kesin skoru girer | Raspberry Pi (systemd servisi: `tahmin-live`) |
| `telegram-bot/sync_standings.py` | Süper Lig ve Avrupa kupalarının puan durumunu ESPN'den çekip yazar (sitedeki **Süper Lig** ve **Avrupa** sekmeleri) | Raspberry Pi (servis: `tahmin-standings`) |
| `update_scores.py` | ESPN'den biten maçların skorunu yazar (`live_scores.py`'nin bırakmadığı uzatmalı/penaltılı maçlar için) | Raspberry Pi (cron), bu depoda yok |

### Veritabanı güvenliği

- Tablolara tarayıcıdan **doğrudan yazılamaz**. Maçlar ve tahminler herkese açık okunur, oyuncu listesi sadece ad ve kimlik gösterir (`players_public` görünümü).
- Yazma işlemleri yalnızca kontrollü fonksiyonlarla yapılır:
  - `player_login`, `submit_prediction`: oyuncu işlemleri (kapanış, tek tahmin kuralı burada).
  - `admin_*`: yönetici şifresi ister (maç ekle, skor gir/sil, maç sil).
  - `bot_*`: otomasyon anahtarı ister, sadece maç ekleme, boş skora skor yazma ve Telegram işlemlerine yetkilidir. Maç silemez.
- `config.js` içindeki **publishable** anahtar tarayıcıda görünmek üzere tasarlanmıştır. `secret` / `service_role` anahtarını, yönetici şifresini, otomasyon anahtarını ve Telegram token'ını **asla** depoya koyma.

## Kurulum

### 1. Supabase

1. supabase.com'da proje oluştur.
2. SQL Editor'de sırayla çalıştır: `schema.sql`, `seed.sql`, `bot.sql`, `telegram.sql`, `live.sql`, `extra.sql`, `events.sql`, `standings.sql`, `chat.sql`, **`chat_images.sql`** (sohbete fotoğraf ekleme), sonra **`members.sql`** (eski şifresiz giriş fonksiyonlarını siler ve üyelik sistemini kurar), sonra **`telegram_link.sql`** (Telegram bağlantısını üyelik oturumuna bağlar), sonra **`chat_reactions.sql`** ve **`chat_reactions_any.sql`** (sohbet tepkileri, ikincisi her emojiye izin verir; sohbet fotoğrafları için `chat_images.sql` de çalıştırılmış olmalı), sonra sohbet ve tahmin eklentileri (her biri siteyi yayınlamadan **önce**): **`chat_reply.sql`** (mesaja yanıt), **`chat_typing.sql`** ("yazıyor…"), **`chat_reads.sql`** (okundu bilgisi), **`chat_edit.sql`** (mesaj silme/düzenleme), **`pred_social.sql`** (tahminlere tepki, sohbette tahmin alıntısı), **`chat_gif.sql`** (GIF dosyası), **`chat_giphy.sql`** (GIF arama), **`pred_edit.sql`** (tahmini bir kez değiştirme), **`pred_hidden.sql`** (tahminler kapanışa kadar gizli; 3. bölümü siteyi yayınladıktan **sonra**) ve **`pred_audit.sql`** (tahmin denetim kaydı, siteye dokunmaz; bkz. "Tahminim kayboldu denirse nasıl bakılır"). Bildirimler (`push.sql`, `reveal_push.sql`) ve takım logoları (`logos.sql`) için ilgili bölümlere bak.
3. Yönetici şifresini belirle (`BURAYA_SIFRE` yerine kendi şifren):

```sql
insert into admin_config (key, value)
values ('admin_hash', crypt('BURAYA_SIFRE', gen_salt('bf')))
on conflict (key) do update set value = excluded.value;
```

4. `bot.sql` içindeki yorum satırındaki örneğe göre otomasyon anahtarını belirle (uzun, rastgele bir metin).
5. Project Settings > API'den proje adresini ve **publishable** anahtarı al, `config.js`'e yaz.

### 2. Render (site)

New > Static Site > bu depoyu seç. Branch: `main`, Build Command: boş, Publish Directory: `.`. Her `git push` siteyi otomatik günceller.

### 3. Raspberry Pi (betikler)

`~/tahmin-bot` klasörü:

```bash
mkdir -p ~/tahmin-bot && cd ~/tahmin-bot
R=https://raw.githubusercontent.com/Alper-Yetik/tahmin-ligi-render/main/telegram-bot
curl -fsSLO $R/bot.py && curl -fsSLO $R/sync_fixtures.py && curl -fsSLO $R/tahmin-bot.service
curl -fsSL $R/config.example.json -o config.json
nano config.json        # token, supabase adresi/anahtarı ve otomasyon anahtarını doldur
chmod 600 config.json
python3 bot.py --check  # Telegram ve Supabase bağlantısını dener
```

**Telegram botu (sürekli servis, mesajlara anında cevap verir):**

```bash
sudo cp tahmin-bot.service /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now tahmin-bot
systemctl is-active tahmin-bot
```

**Yeni maç ekleme (saatte bir):**

```bash
python3 sync_fixtures.py --dry-run     # önce dene, hiçbir şey eklemez
(crontab -l 2>/dev/null; echo "7 * * * * /usr/bin/python3 /home/alper/tahmin-bot/sync_fixtures.py") | crontab -
```

> `raw.githubusercontent.com` dosyaları birkaç dakika önbellekte tutabilir. Yeni yayınlanan bir dosyayı hemen indireceksen adreste `main` yerine commit numarasını kullan.

## Sohbet

Sitedeki **Sohbet** sekmesinde oyuncular adlarıyla mesaj yazar (en fazla 300 karakter). Sayfa açıkken 4 saniyede bir yenilenir, başka sekmedeyken okunmamış mesaj sayısı sekmenin yanında görünür. Bir oyuncu 2 saniyede birden fazla, tüm sohbet dakikada 40'tan fazla mesaj yazamaz. Son 500 mesaj tutulur, eskileri otomatik silinir. Yönetici girişi yapınca her mesajın yanında "sil" bağlantısı çıkar.

Mesajlar gün gün gruplanır: günlerin arasında "Bugün", "Dün", "9 Eki Cum" gibi (Türkiye saatine göre) ayraç durur, her mesajın yanında saati yazar. Sohbeti kaydırırken o anki günün etiketi üstte yapışık kalır, yeni güne gelince eski günün etiketini yukarı iterek yerine geçer. Kaydırmayı bırakınca (yaklaşık 1,3 saniye sonra) sadece tepeye yapışmış etiket kaybolur, mesajların arasındaki ayraçlar yerinde kalır (WhatsApp gibi).

**Yanıt verme (WhatsApp gibi):** Giriş yapmış üye bir mesajı telefonda sağa kaydırarak, basılı tutunca çıkan menüdeki **↩** ile ya da bilgisayarda balonun yanındaki **↩** düğmesiyle yanıtlar. Yazı kutusunun üstünde yanıtlanan mesajın özeti çıkar (**×** ile iptal edilir). Gönderilen mesajda yanıtlanan mesaj alıntı olarak görünür, alıntıya basınca asıl mesaja gidilir ve kısa süre vurgulanır. Yanıtlanan mesaj silinirse alıntı kaybolur, yanıt kalır. Kurulum: `chat_reply.sql`.

**Emoji seçici (bilgisayar):** Yazı kutusunun yanındaki **🙂** düğmesi emoji panelini açar, emojiye basınca yazı kutusunda imlecin olduğu yere eklenir, panel açık kalır (birden fazla seçilebilir). GIF paneliyle birlikte açılmaz, biri açılınca öteki kapanır. Telefonda düğme gizlidir, çünkü telefonun kendi emoji klavyesi vardır.

**GIF arama (Giphy):** Yazı kutusunun yanındaki **GIF** düğmesi paneli açar: açılışta popüler GIF'ler listelenir, yazdıkça (yazmayı bıraktıktan yarım saniye sonra) aranır, GIF'e basınca hemen sohbete gider (yazı kutusunda yazılı bir şey varsa altyazı olur). GIF dosyası yüklenmez, mesajda sadece Giphy kimliği saklanır, görsel Giphy'den gelir. Anahtar `config.js` içindeki `GIPHY_KEY`'dedir (tarayıcıda görünmek üzere tasarlanmıştır, [developers.giphy.com](https://developers.giphy.com/) üzerinden ücretsiz alınır; anahtar yoksa panel "GIF araması kurulmamış" der). Ücretsiz "beta" anahtar **saatte 100 istekle** sınırlıdır ve bu limit sitedeki herkes için ortaktır: bu yüzden arama gecikmeli yapılır ve sonuçlar 10 dakika önbellekte tutulur. Limit dolarsa panel "GIF servisi şu an yoğun" der. Anahtar kötüye kullanılırsa Giphy panelinden yenisi üretilip `config.js`'e yazılır. Panelde Giphy şartı gereği "Powered by GIPHY" yazar. Kurulum: `chat_giphy.sql`.

**GIF gönderme:** Sohbetteki fotoğraf düğmesiyle galeriden bir GIF seçince ya da klavyenin GIF'ini (veya kopyalanmış bir görseli) yazı kutusuna **yapıştırınca** GIF hareketli olarak gönderilir. Fotoğraflar küçültülüp JPEG'e çevrilir, GIF'ler animasyon bozulmasın diye olduğu gibi yüklenir. GIF en fazla 2,5 MB olabilir (sunucu sınırı 3 MB). Kurulum: `chat_gif.sql` (klasör sınırını 3 MB'a çıkarır ve GIF'e izin verir).

**Okunmamış ayracı ve "en alta in" düğmesi:** Sohbeti açınca en son görülen mesajdan sonra gelenlerin başına "3 okunmamış mesaj" ayracı konur ve liste ilk okunmamışa kayar (sohbeti hiç açmamış üyede ayraç çıkmaz, liste en alta iner). Eski mesajlara bakmak için yukarı kaydırınca sağ altta **↓** düğmesi belirir, üstünde altta kalan yeni mesaj sayısı yazar, basınca en alta iner. Veritabanı gerektirmez, tamamen sitede çalışır.

**Tahminlere tepki ve sohbette alıntılama:** Maç kartının altındaki bir üyenin tahmin etiketine (örn. "Ali 2-1") telefonda **basılı tutunca** (bilgisayarda tıklayınca) sohbetteki gibi bir pencere açılır: 👍 ❤️ 😂 😮 😢 🔥 ⚽ hızlı emojileri, **+** ile tüm emojiler ve **↩** ile alıntılama. Bir üye bir tahmine en fazla bir tepki bırakır (aynısına tekrar basınca kalkar, başkasına basınca değişir), tepkiler etiketin **sağ alt köşesinde** küçük bir kutucuk olarak görünür, pencerede kimin ne bıraktığı listelenir. Misafirler tepkileri görür, bırakamaz. **↩** sohbeti açar ve yazı kutusunun üstüne "Tahmin · Ali: Galatasaray - Fenerbahçe · 2-1" alıntısını koyar. Yorumu yazıp gönderince sohbette mesajın içinde tahmin kutusu çıkar (kim, hangi maç, kaç-kaç, maç bittiyse sonuç ve puan). Kutuya basınca ilgili maç kartına gidilir. Maç kartlarının kendisi değişmez. Kurulum: `pred_social.sql`.

**Mesaj silme ve düzenleme:** Giriş yapmış üye kendi mesajında tepki çubuğunu açınca (☺ ya da telefonda basılı tutma) **✎** ve **🗑** düğmelerini görür. **Sil** mesajı herkes için siler, yerinde "🚫 Bu mesaj silindi" kalır (metin, fotoğraf bağlantısı ve tepkiler temizlenir; o mesaja yapılmış yanıtların alıntısı da "Bu mesaj silindi" olur). Fotoğrafın kendisi depolamada durur ama hiçbir yerden bağlantısı kalmaz. **Düzenle** metni yazı kutusuna getirir, sadece gönderdikten sonra 15 dakika içinde yapılır (süreyi sunucu denetler), mesajın yanında "düzenlendi" yazar. Başkasının mesajı silinemez ya da değiştirilemez, yönetici "sil" bağlantısıyla mesajı tamamen kaldırabilir. Kurulum: `chat_edit.sql`.

**Okundu bilgisi (WhatsApp'taki tikler gibi):** Kendi mesajlarının yanında saatin yanında tik görünür: ✓ gönderildi, ✓✓ en az bir kişi okudu, mavi ✓✓ herkes okudu (herkes: tahmin giren, sohbette yazan ya da okuma kaydı olan tüm üyeler; sohbeti hiç açmamış olanlar da sayılır, yani biri açmadıkça mavi olmaz). Tike basınca "Okuyanlar" ve "Okumayanlar" listesi açılır. Sohbet açıkken ve sekme görünürken site her üyenin okuduğu en son mesajı kaydeder (geriye gitmez). Okuyanlar listesinde her kişinin **ne zaman okuduğu** da yazar (örn. "Bugün 15:32"); bu, her üyenin okuma ilerlemesinin kaydından hesaplanır, kayıt 60 gün tutulur; kayıt başlamadan önceki okumalarda zaman yaklaşıktır (üyenin son okuma zamanı gösterilir). Kurulum: `chat_reads.sql`, ardından `chat_reads_log.sql`.

**Yazıyor… göstergesi:** Giriş yapmış bir üye yazı kutusuna yazarken diğerlerinin sohbetinde kutunun üstünde "Ali yazıyor…" (iki kişiyse "Ali ve Veli yazıyor…", daha fazlaysa "3 kişi yazıyor…") çıkar. Site yazarken en çok 2,5 saniyede bir sinyal gönderir, sohbet açıkken 2 saniyede bir bakar. Son 5 saniyede yazmış ve mesaj göndermemiş olanlar sayılır, mesajı gönderen hemen listeden düşer. Kendi yazdığın sana görünmez. Kurulum: `chat_typing.sql`.

**Tepkiler (WhatsApp gibi):** Giriş yapmış üye bir mesajın altındaki **☺** düğmesiyle 👍 ❤️ 😂 😮 😢 🔥 ⚽ hızlı emojilerinden birini, ya da yanındaki **+** ile açılan listeden herhangi bir emojiyi bırakır. Bir üye bir mesaja en fazla bir tepki bırakır: aynı emojiye tekrar basınca tepki kalkar, başka emojiye basınca değişir. Mesajın altında emoji kutucukları ve sayıları görünür, kutucuğun üstüne gelince (ya da uzun basınca) kimlerin bıraktığı yazar. Misafirler tepkileri görür ama bırakamaz. Üye başına dakikada en fazla 30 tepki işlemi. Kurulum: `chat_reactions.sql`, ardından `chat_reactions_any.sql` (tepki olarak emojinin kendisi saklanır; harf, rakam ve HTML işaretleri reddedilir). Mesaj silinince tepkileri de silinir.

Mesaj yazmak için giriş yapmak gerekir, mesaj üyenin kendi adıyla görünür. Tablo (`chat_messages`) tarayıcıdan doğrudan yazılamaz, sadece oturum anahtarı isteyen `send_chat` fonksiyonuyla yazılır. Kurulum: `chat.sql`, `members.sql`.

**Fotoğraf:** Mesaj yazma kutusunun yanındaki resim düğmesiyle fotoğraf eklenebilir (yazı olmadan da gönderilir). Fotoğraf tarayıcıda küçültülür (en çok 1280 piksel, jpeg, yaklaşık 500 KB), Supabase Storage'daki herkese açık `chat-images` klasörüne rastgele bir adla yüklenir ve mesaja sadece bu ad yazılır. Sohbette küçük görünür, tıklayınca büyür. Yalnızca giriş yapmış üyeler `send_chat_image` fonksiyonuyla gönderebilir, dakikada en çok 10 fotoğraf sınırı vardır. Yönetici mesajı silince fotoğraf sohbetten kalkar ama dosya klasörde kalır (Supabase panelindeki Storage bölümünden elle silinebilir). Kurulum: `chat_images.sql`.

## Üyelik

- **Üye ol:** Kullanıcı adı (2-24 karakter) ve en az 6 karakterlik şifre. Kullanıcı adının baş harfi kayıtta otomatik büyük yapılır (Türkçe kurala uygun: `i` → `İ`, `ı` → `I`), gerisi yazıldığı gibi kalır. Şifre veritabanında bcrypt ile saklanır, geri okunamaz.
- **Giriş:** Başarılı girişte cihaza 60 günlük bir oturum anahtarı verilir (veritabanında sadece özeti saklanır). Tahmin ve sohbet işlemleri bu anahtarla yapılır, kullanıcı adı yazarak yapılamaz.
- **Kilitlenme:** 5 yanlış şifre ya da kod denemesinde hesap 15 dakika kilitlenir.
- **Şifre değiştirme:** Giriş yapmış üye "şifre değiştir" ile değiştirir, diğer cihazlardaki oturumları kapanır.
- **Çıkış yap:** Üstteki "çıkış yap" oturumu bu cihazda ve veritabanında kapatır. Çıkınca misafir görünümüne dönülür (okumak serbest, yazmak için giriş gerekir).
- **Eski (şifresiz) oyuncular ve şifresini unutanlar:** Yönetici girişi yapınca **Yönetim** sekmesindeki **Oyuncular** listesinden oyuncunun yanındaki "Kod üret" ya da "Şifreyi sıfırla" düğmesine basar. Çıkan tek kullanımlık kodu (örn. `A3F0-9C21`) oyuncuya iletir. Oyuncu **Kodum var** sekmesinde kullanıcı adı, kod ve yeni şifresiyle hesabını sahiplenir. Kod bir kez kullanılır, kodu yönetici sadece üretildiği anda görür.
- Telegram hatırlatması oturum anahtarına bağlıdır: üye giriş yapınca "Telegram'dan hatırlat"a basar, site 15 dakikalık tek kullanımlık kod üretir (bkz. "Telegram hatırlatması").

## Canlı puan durumu

- Raspberry'deki `live_scores.py` sürekli servis olarak (`tahmin-live`) çalışır, maç sürerken 20 saniyede bir kontrol eder. Başlamış ve henüz kesin skoru girilmemiş maçlar varsa ESPN'den anlık skoru ve dakikayı çeker, Supabase'e yazar (`live_home`, `live_away`, `live_minute`, `live_state`). Böyle bir maç yoksa hiçbir ağ isteği yapmadan çıkar.
- Site canlı maçı "Canlı maçlar" bölümünde kırmızı skor ve dakika ile gösterir, tahminlerin yanında **şimdilik** kazanılan puanı yazar ve **Sıralama** sekmesini şimdiki skora göre hesaplar. Canlı maç varken sayfa 15 saniyede bir yenilenir.
- **Kartlar:** Maç kartında her takımın adının üstünde sarı ve kırmızı kart sayısı görünür (kart yoksa hiçbir şey görünmez). Canlıyken güncellenir, maç bittikten sonra da kalır. Betik kartları ESPN'in maç olaylarından sayar.
- **Uzatma süresi:** Dördüncü hakem uzatmayı gösterince canlı maçta dakikanın altında "Uzatma: 4 dk" yazar. Bu bilgi ESPN'in maç yorumundaki "Fourth official has announced N minutes of added time" satırından okunur. Dakika `45+2'` gibi, uzatmada geçen süreyi gösterir.
- **Gol ve kart olayları:** Maç kartının altında, hangi oyuncunun gol attığı ya da kart gördüğü dakikasıyla listelenir (ev sahibi solda, deplasman sağda). Penaltı golü `(P)`, kendi kalesine gol `(k.k.)` ile işaretlenir. Veri ESPN'in maç olaylarından gelir, `live_scores.py` yazar. Kurulum: `events.sql`'i Supabase'de bir kez çalıştır, sonra Raspberry'deki `live_scores.py`'yi yenile.
- **İlk yarı skoru:** Maç kartında skorun altında İY skoru görünür. `ht.sql` matches tablosuna `ht_home`/`ht_away` ekler; maç devre arasına girince (`live_state = ht`) canlı skor tetikleyiciyle buraya yazılır, Raspberry tarafında değişiklik gerekmez. Geçmiş maçların İY skorları ESPN maç özetinden dolduruldu. ("MS · İY 1-1"; canlı maçta ikinci yarıda da).
- **Sohbet bildirimleri (telefon):** Ana ekrana eklenen uygulamada başlıktaki "🔔 Bildirimleri aç" ile açılır; sohbete mesaj gelince (kendi mesajın hariç) telefona bildirim gelir, dokununca sohbet açılır. iPhone'da iOS 16.4+ ve siteyi Safari'den Paylaş → Ana Ekrana Ekle ile ekleyip oradan açmak gerekir. Kurulum: `push.sql` (abonelik tablosu, `push_claim`, yeni mesajda pg_net ile fonksiyonu çağıran tetikleyici); Supabase Edge Function `chat-push` (`supabase/functions/chat-push/index.ts`, "Verify JWT" kapalı); Edge Functions > Secrets'ta `VAPID_PUBLIC_KEY` ve `VAPID_PRIVATE_KEY` (açık anahtar `index.html`'deki `VAPID_PUBLIC` ile aynı olmalı). `sw.js` bildirimi gösterir, `manifest.json` ve `icons/` ana ekran simgesidir.
- **"Tahminler açıklandı" bildirimi:** Bir maçın tahminleri açıldığında (maça 5 saat kala) bildirim açmış herkese "🔓 Tahminler açıklandı · Ev - Deplasman" bildirimi gider. Kurulum: `reveal_push.sql` (pg_cron her dakika `reveal_push_tick()` çalıştırır, yeni açılan maç varsa `chat-push` fonksiyonunu çağırır; fonksiyon `push_claim_reveals()` ile her maçı bir kez gönderir).
- **Ziraat Türkiye Kupası:** ESPN'de kupa olmadığı için `sync_cup.py` TFF'nin "Fikstür ve Sonuçlar" sayfasını (pageID=598) okur: FB/GS/BJK'nin yeni kupa maçlarını ekler, oynanmamış maçın saati değişirse günceller, maç başladıktan 3 saat sonra skoru yazar. Skor 90 dakikanın sonucudur; uzatma "(Uzt. ..)" ve penaltı "(Pen. ..)" sayılmaz. Kupa maçında canlı skor yoktur. Kurulum (Pi): dosyayı `~/tahmin-bot`'a indir, `python3 sync_cup.py --dry-run` ile dene, cron'a ekle: `(crontab -l; echo "*/30 * * * * /usr/bin/python3 /home/alper/tahmin-bot/sync_cup.py") | crontab -`. Kayıt: `~/tahmin-bot/cup.log`.
- **Oyuncu aktivitesi (yönetici):** Yönetim panelindeki "Aktivite" bölümünde her oyuncunun durumu (● Aktif / ● Ekranda açık, boşta / ● Arka planda açık / son görülme), cihazı ve iki ayrı süre görünür (bugün, 7 gün, toplam; saniye hassasiyetinde): **aktif süre** (sayfa önde, pencere seçili ve son 2 dakikada dokunma/kaydırma/klavye/fare) ve **açık kalan süre** (sayfa açık ve çalışıyorken her durumda, arka plandaki sekme dahil). Süreyi tarayıcı ölçer, her durum değişikliğinde ve en geç 30 sn'de bir `activity_ping2` ile gönderir; sunucu son bildirimden bu yana geçen gerçek süreden fazlasını kabul etmez. Telefonda arka plana alınan sayfa durduğu için o süre sayılmaz. Kurulum: `activity.sql` sonra `activity2.sql`.
- **Oyuncu adına tahmin (yönetici):** Yönetim panelindeki "Oyuncu adına tahmin" bölümünde maç ve oyuncu seçilip skor girilir; varsa eski tahminin üzerine yazar. Kapanış saatine bakmaz, oyuncunun tek seferlik değiştirme hakkına dokunmaz; her kayıt `prediction_audit`e `/rpc/admin_set_prediction` olarak düşer. Kurulum: `admin_pred.sql`.
- **Yenile düğmesi:** Başlığın sağ üstünde; ana ekrandan açılan uygulamada tarayıcının yenile tuşu olmadığı için.
- **Takım logoları:** Maç kartlarında ve Süper Lig / Avrupa puan durumlarında ESPN takım logoları görünür. `logos.sql` `team_logos` tablosunu (takım adı → ESPN takım kimliği) ve otomasyonun yeni takım eklemesi için `bot_upsert_logo` fonksiyonunu kurar; maçlardaki ve puan durumlarındaki 123 takım dolduruldu. `sync_standings.py` puan durumu satırına ESPN takım kimliğini (`i`) de yazar; site önce onu, yoksa tablodaki adı kullanır. Raspberry'deki `sync_fixtures.py` yeni maç eklerken rakibin logosunu da yazar (Raspberry'deki dosyayı güncellemek gerekir; güncellenmezse yeni rakipte logo yerine baş harfler görünür). Logo yüklenemezse sitede renkli nokta / baş harfler kalır.
- **Sıralama tablosunda takım sütunları:** FB, GS ve BJK sütunları, oyuncunun o takımın maçlarından topladığı puanı gösterir (bitmiş ve canlı maçlar). İki takımın birbiriyle oynadığı derbide puan yalnız ev sahibi takımın sütununa yazılır; böylece üç sütunun toplamı genel puana eşit olur.
- Canlı puanlar geçicidir. Maç normal sürede bitince `live_scores.py` kesin skoru kendisi yazar (uzatmalı/penaltılı maçları `update_scores.py`'ye ya da Yönetim sekmesine bırakır) ve puanlar kesinleşir. Canlı veri 10 dakikadır güncellenmediyse site onu canlı saymaz. Kesin skor hiç gelmezse maç "Oynanan maçlar"a geçer, son canlı skor "kesinleşmedi" notuyla gösterilir ve sıralamada sayılır.

```bash
cd ~/tahmin-bot && python3 live_scores.py --dry-run     # ne yazacağını gösterir
# Önerilen: sürekli servis, maç sürerken 20 saniyede bir kontrol eder
curl -fsSLO https://raw.githubusercontent.com/Alper-Yetik/tahmin-ligi-render/main/telegram-bot/tahmin-live.service
sudo cp tahmin-live.service /etc/systemd/system/ && sudo systemctl daemon-reload && sudo systemctl enable --now tahmin-live
tail -20 ~/tahmin-bot/live.log
```

Servis kullanırsan cron'daki `live_scores.py` satırını kaldır (`crontab -e`), ikisi aynı anda çalışmasın. Cron ile en sık dakikada bir çalışır:
`* * * * * /usr/bin/flock -n /tmp/tahmin-live.lock /usr/bin/python3 /home/alper/tahmin-bot/live_scores.py`.
ESPN'in canlı verisi zaten yaklaşık 30-60 saniyede bir yenilenir, 20 saniyeden sık sormanın faydası yoktur.

## Puan durumları

Sitenin üstündeki **Süper Lig** ve **Avrupa** sekmeleri güncel puan durumunu gösterir. Avrupa sekmesinde Şampiyonlar Ligi, Avrupa Ligi ve Konferans Ligi arasında geçiş yapılır (açılışta Şampiyonlar Ligi). Fenerbahçe, Galatasaray ve Beşiktaş satırları vurgulanır, renkli şeritler ve altındaki açıklama (Şampiyonlar Ligi, play-off, küme düşme vb.) ESPN'den gelir. Telefonda A/Y (atılan/yenilen gol) sütunları gizlenir.

Veriyi Raspberry'deki `sync_standings.py` ESPN'den çeker ve Supabase'deki `standings` tablosuna yazar. Sürekli servis olarak (`tahmin-standings`) çalışır: maç sürerken 30 saniyede bir, maç yokken 2 dakikada bir bakar ve sadece değişen tabloyu yazar.

**Canlı puan durumu:** ESPN'in resmi tablosu ancak maç bitince güncellenir. Bu yüzden betik, ligde oynanan maçların anlık skorlarını resmi tablonun üstüne uygular ("maç şu skorla biterse tablo böyle olur"). Etkilenen takımların satırında "● CANLI" ve anlık skor görünür. Resmi tablo maçı içerince canlı hesap kendiliğinden bırakılır. Sıralama puan, averaj ve atılan gole göre yapılır (Süper Lig'in ikili averaj gibi ayrıntılı kuralları uygulanmaz, bu yüzden eşit puanda küçük fark olabilir). Eleme turu maçları lig tablosunu etkilemez. Sayfa Süper Lig/Avrupa sekmesi açıkken tabloyu canlı maçta 15 saniyede bir yeniler.

Kurulum: `standings.sql`'i Supabase'de bir kez çalıştır, sonra:

```bash
cd ~/tahmin-bot
curl -fsSLO https://raw.githubusercontent.com/Alper-Yetik/tahmin-ligi-render/main/telegram-bot/sync_standings.py
curl -fsSLO https://raw.githubusercontent.com/Alper-Yetik/tahmin-ligi-render/main/telegram-bot/tahmin-standings.service
python3 sync_standings.py --dry-run     # önce dene, hiçbir şey yazmaz
sudo cp tahmin-standings.service /etc/systemd/system/ && sudo systemctl daemon-reload && sudo systemctl enable --now tahmin-standings
tail -20 ~/tahmin-bot/standings.log
```

Daha önce saatlik cron satırı eklediysen kaldır (`crontab -e`), ikisi aynı anda çalışmasın.

Sezon yılı otomatik bulunur (Temmuz'dan itibaren yeni sezon). Takım adları ESPN'de İngilizce harfle gelir, `sync_standings.py` içindeki `NAMES` listesinde olanlar Türkçe yazılır (ör. Kasimpasa → Kasımpaşa), eksik olanı oraya ekleyebilirsin.

## Telegram hatırlatması

1. Üye siteye giriş yapar, üstteki **"Telegram'dan hatırlat"** bağlantısına tıklar ve botta **Başlat**'a basar. Site, giriş yapmış üyenin oturum anahtarıyla **15 dakika geçerli, tek kullanımlık bir kod** üretir ve botu o kodla açar (`t.me/uclu_tahmin_bot?start=<kod>`). Bot kodu veritabanına gönderir, kod sadece o üyeyi bağlar. Oyuncu kimliğini bilmek yetmez. Kurulum: `telegram_link.sql`. Kodu bot'a verilen eski (oyuncu kimliğiyle bağlayan) fonksiyon, botu güncelledikten sonra `drop function if exists bot_link_telegram(text, uuid, bigint);` ile silinir.
2. Bir maçın tahmin kapanışına **3 saat kala** (maçtan 8 saat önce), tahmin girmemiş ve Telegram'ı bağlamış oyunculara bot özel mesaj atar. Aynı maç için bir kez.
3. Girenlere ve bağlamayanlara mesaj gitmez.

Bot kullanıcı adı: `@uclu_tahmin_bot`.

## Yönetim

Sayfanın altındaki **Yönetici girişi** ile şifreyi girince **Yönetim** sekmesi açılır: maç ekle, skor gir/sil, maç sil. Normalde skorları ve yeni maçları betikler girer, burası yanlış ya da eksik olduğunda elle düzeltmek içindir.

## Günlük kontrol komutları (Raspberry Pi)

```bash
tail -20 ~/tahmin-bot/bot.log           # bot: gelen mesajlar, gönderilen hatırlatmalar
tail -20 ~/tahmin-bot/fixtures.log      # yeni eklenen maçlar
tail -20 ~/tahmin-ligi/log.txt          # skor betiği
journalctl -u tahmin-bot -n 20 --no-pager
journalctl -u tahmin-live -n 20 --no-pager   # canlı skor servisi
tail -20 ~/tahmin-bot/live.log          # canlı skor: yazılan skor, olay ve kesin skor satırları
sudo systemctl restart tahmin-bot       # bot kodunu güncelledikten sonra
crontab -l                              # zamanlanmış işler
```

## Sorun giderme

| Belirti | Olası neden |
|---|---|
| Bot cevap vermiyor | `systemctl is-active tahmin-bot` ve `bot.log`'a bak. Eski cron satırı varsa kaldır (iki süreç aynı anda mesaj okuyamaz). |
| "Telegram'dan hatırlat" bağlantısı çıkmıyor | Önce giriş yap. Sayfayı Ctrl+F5 ile yenile. |
| Bot "Bağlanamadı" diyor | Kodun süresi (15 dk) dolmuş ya da bir kez kullanılmış. Siteden bağlantıya tekrar tıkla. Bot `bot.py` eski sürümse güncelle. |
| Telegram token `Unauthorized` | Token yanlış kopyalanmış ya da BotFather'da yenilenmiş. `0` (sıfır) ile `O` (harf) karışabilir, kopyala-yapıştır yap. |
| Skor girilmiyor | `~/tahmin-ligi/log.txt`'ye bak. Gerekirse Yönetim sekmesinden elle gir. |
| Yeni maç gelmiyor | `fixtures.log`'a bak. ESPN'in veri biçimi değişmiş olabilir. |
| Supabase yanıt vermiyor | Ücretsiz projeler 1 hafta kullanılmazsa duraklatılır, panelden tek tıkla açılır. |
| Üye "tahminim silinmiş / görünmüyor" diyor | Aşağıdaki "Tahminim kayboldu denirse nasıl bakılır" bölümüne bak. Çoğu zaman tahmin kapanıştan sonra denendiği için hiç kaydedilmemiştir. |

### Tahminim kayboldu denirse nasıl bakılır

Bir tahmin satırını silen hiçbir üye işlemi yoktur (üye silemez, Yönetim sekmesinde de tahmin silme yok). Satır ancak **maç silinirse** (o maçın tüm tahminleri gider) ya da **oyuncu silinirse** (oyuncunun tüm tahminleri gider) kaybolur. "Silinmiş" denen çoğu durumda tahmin aslında hiç kaydedilmemiştir, en sık nedeni tahmin kapanışının (maçtan 5 saat önce) geçmiş olmasıdır. Sırayla bak:

**Önce denetim kaydına bak (6 Aralık 2026'dan beri, kalıcı).** `pred_audit.sql` her tahmin eklemesini, değiştirmesini ve silinmesini `prediction_audit` tablosuna, reddedilen her kaydetme/değiştirme denemesini (süre doldu, oturum yok, zaten girdin…) `prediction_attempts` tablosuna yazar. İkisi de tarayıcıdan okunamaz, sadece SQL Editor'den bakılır:

```sql
-- Bir maçın ya da üyenin tahmin geçmişi (TSİ)
select to_char(at at time zone 'Europe/Istanbul','DD.MM HH24:MI:SS') as saat, action, nick, match_id,
       old_h||'-'||old_a as eski, new_h||'-'||new_a as yeni, coalesce(api_path, 'panel/SQL') as kaynak
from prediction_audit where match_id = 'MAÇ_KİMLİĞİ' or nick = 'ÜYE_ADI' order by at;

-- Reddedilen denemeler
select to_char(at at time zone 'Europe/Istanbul','DD.MM HH24:MI:SS') as saat, fn, nick, match_id, h||'-'||a as skor, error
from prediction_attempts where match_id = 'MAÇ_KİMLİĞİ' or nick = 'ÜYE_ADI' order by at;
```

Nasıl okunur: `insert` satırı varsa tahmin kaydedilmiştir. `delete` satırı varsa silinmiştir: kaynak `/rpc/admin_delete_match` ise maç silindiği için, `panel/SQL` ise Supabase panelinden elle. `prediction_attempts`'te `closed` varsa üye kapanıştan sonra denemiştir. İki tabloda da hiçbir şey yoksa üye o maç için kaydet düğmesine hiç basmamıştır (ya da istek sunucuya hiç ulaşmamıştır). Nasıl çalışır: `predictions` tablosundaki bir tetikleyici her satır değişikliğini yazar; `submit_prediction` ve `change_prediction` asıl gövdeleri `*_core` adıyla saklanıp önlerine yalnızca reddedilen sonuçları kaydeden ince bir fonksiyon konmuştur (davranış ve dönüş değeri aynı). Denetim kaydından önceki olaylar için aşağıdaki adımları kullan:

1. **Veritabanında var mı?** Supabase > SQL Editor:

```sql
select p.nick, pr.match_id, pr.h||'-'||pr.a as skor, pr.edited,
       to_char(pr.created_at at time zone 'Europe/Istanbul','DD.MM HH24:MI:SS') as girildi_tsi
from predictions pr join players p on p.id = pr.player_id
where pr.match_id = 'MAÇ_KİMLİĞİ' or p.nick = 'ÜYE_ADI'
order by pr.created_at desc;
```

   `select n_tup_ins, n_tup_upd, n_tup_del from pg_stat_user_tables where relname = 'predictions';` tablonun toplam eklenen/güncellenen/silinen satır sayısını verir (hangi satırların silindiğini göstermez). Tablo tarayıcıdan doğrudan okunamaz, herkese açık görünüm `predictions_public`'tir (skorlar kapanışa kadar boş gelir).
2. **Kaydetme çağrısı yapılmış mı?** Supabase > **Logs > API Gateway**: üstteki tarih aralığını olayın saatine ayarla (saatler yerel saattir, TSİ) ve arama kutusuna `submit_prediction` yaz (tahmin değiştirme için `change_prediction`). "Tahmini kilitle"ye her basış bir `POST /rest/v1/rpc/submit_prediction` satırıdır (öncesinde bir `OPTIONS`). Çağrı reddedilse de (örneğin kapanış geçtiyse) satır görünür, çünkü sunucu bu durumda da HTTP 200 döner. Sonucu (kabul/ret) günlük göstermez, onu 1. adımdaki `created_at` ile karşılaştırarak anlarsın: her POST'a bir satır karşılık geliyorsa hepsi kaydedilmiştir, POST fazlaysa reddedilmiştir, ilgili maç için hiç POST yoksa düğmeye basılmamıştır ya da istek sunucuya hiç ulaşmamıştır (bağlantı kopması gibi).
3. **Günlükler yalnızca son yaklaşık 24 saat saklanır** (ücretsiz paket), bu yüzden şikâyet gelince hemen bak. Daha eskisi için elde sadece 1. adım vardır.
4. **Üyenin başka bir maça girmiş olması** sık görülen karışıklıktır: 1. adımda üyenin son kayıtlarının saatine ve maçına bak (kapanıştan hemen sonra bir sonraki maça girilmiş olabilir).

Örnek (6 Aralık 2026, Beşiktaş - Samsunspor, kapanış 11:00): bir üye 3-1 girdiğini söyledi. Veritabanında o maça kaydı yoktu, 24 saatlik günlükte o üyenin tek kaydetme çağrısı 11:05:00'daydı ve bir sonraki maça (AEK Atina - Galatasaray, 3-1) satır oluşmuştu. Kapanıştan sonra gelen tahmin reddedilir ve satır oluşmaz.

## Bilinen sınırlar

- Şifre sıfırlama yöneticiye bağlıdır (e-posta ile kendiliğinden sıfırlama yok).
- Skor ve fikstür verisi ESPN'in herkese açık verisinden gelir, hatalı ya da gecikmeli olabilir. Skorlar tek kaynaktan alınır.
- Betiklerin çalışması için Raspberry Pi'nin açık ve internete bağlı olması gerekir.
