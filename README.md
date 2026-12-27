# yeniden-basliyoruz

## Menü portu: VALKYRIE

`script` (bvc.dabest 5.1) içindeki menü, `ana-menu.lua`'daki **VALKYRIE** arayüzüyle
değiştirildi. Çıktı: `ana-script.lua`.

Orijinal `Library` modülü silinmedi; `sources.Library`, `sources.ThemeManager` ve
`sources.SaveManager` yerlerinde duruyor (`lib2` / `lib3` onları kullanmaya devam ediyor).
Sadece `Main` modülünün `lib` değişkeni yeni menüye bağlandı.

### Dosyalar

| Yol | Açıklama |
| --- | --- |
| `ana-script.lua` | Deliverable — `script` + VALKYRIE menüsü. `build.py` üretir, elle düzenlenmez. |
| `menu-port/valkyrie-core.lua` | `ana-menu.lua`'dan üretilen arayüz katmanı (splice satırları çıkarılmış). |
| `menu-port/build-ui.py` | `valkyrie-core.lua` → `valkyrie-ui.lua` üreteci. |
| `menu-port/valkyrie-lib.lua` | Eski `Library` API'sini karşılayan facade. |
| `menu-port/build.py` | Tüm parçaları birleştirip `script` içine yerleştirir. |
| `menu-port/smoke.lua` | Mock Roblox ortamında Lua 5.5 smoke harness'ı. |
| `menu-port/mock.luau` + `menu-port/luau-drive.lua` | Gerçek Luau VM (luau-web) içinde çalışan harness. |

### Marka (bvc → VALKYRIE)

`build.py` son aşamada üretilen metnin tamamında eski markayı kaldırır (assertion'lı,
hiçbir `bvc` token'ı kalmaz):

| Eski | Yeni | Nerede |
| --- | --- | ------ |
| `bvc.dabest` | `VALKYRIE` | menü başlığı `<b>VALKYRIE</b>`, footer, watermark, notify/dialog başlıkları, startup kartı, chunk adı, uyarılar |
| `Created by bvc` | `Created by VALKYRIE` | About kutusu + banner |
| `BVC*` tanımlayıcıları | `Valkyrie*` | `ValkyrieNeon*` option indexleri, `ValkyrieBuildingUI`, `ValkyrieSearchEmpty`, `ValkyrieFinishStartup`, instance adları (`ValkyrieFeatureCard`, `ValkyrieHover`, ...), tema adları (`Valkyrie Ember`, `Valkyrie Crimson`, ...), kayıt klasörü `Valkyrie/EmberUI`, `ValkyrieLayoutVersion` |
| `bvcBuiltSections` | `valkyrieBuiltSections` | Main içindeki yerel sayaç |

> ⚠️ Tema adları, option indexleri ve `SetFolder` değiştiği için **eski config dosyaları
> yeni script ile okunmaz** (SaveManager `Valkyrie/EmberUI` altına yazar ve layout
> sürümü anahtarı `ValkyrieLayoutVersion` oldu). Temiz başlangıç isteniyorsa bu doğru
> davranış; eski ayarları taşımak istersen `build.py`'deki `BRANDING` tablosundan
> `BVCLayoutVersion` ve `SetFolder` satırlarını çıkarmak yeterli.

### Üretme

```sh
cd menu-port && python3 build.py
```

### Hata raporlayıcı (yükleme hatası ekranda görünür)

`script`'in Bootstrap'i, `Main` içindeki bir hatayı `xpcall` ile yakalayıp **cleanup**'ı
çalıştırıyor ve sadece `warn()` ile konsola yazıyor — yani konsola bakmayan biri için
belirti şudur: **yükleme ekranı gelir, kaybolur ve menü hiç gelmez** (cleanup tüm UI'yi
yok ettiği için). `build.py` bu yüzden Bootstrap'e bağımlılıksız bir hata kutusu enjekte
eder (`menu-port/onerror.py`): hata metnini ekrana çizer, tıklayınca kapanır, 120 sn'de
kendi düşer. Kapatmak için `build.py` içinde `ON_ERROR_BOX = False`.

### Doğrulama

```sh
# 1) Gerçek Luau derleyicisiyle sözdizimi kontrolü (tüm gömülü modüller + dış loader)
python3 .tools/extract-sources.py ana-script.lua /tmp/merged
node .tools/luau-check.mjs ana-script.lua ana-script /tmp/merged/*.luau

# 2) Lua 5.5 (lupa) smoke harness — 19 adım
cd menu-port && /tmp/luav/bin/python -c \
  'from lupa import LuaRuntime; LuaRuntime().execute(open("smoke.lua").read())'

# 3) Gerçek Luau VM çalıştırmaları (node .tools/compose.mjs)
node .tools/compose.mjs             # facade + UI: 19 adım
node .tools/compose.mjs --integrate # gerçek Presentation/Startup/Neon + facade: 11 adım
node .tools/compose.mjs --boot      # tüm Main modülü, Bootstrap gibi; menü inşa edilmeli
```

`--boot` en kapsamlısı: `script`'in 26.000 satırlık `Main` modülünü mock Roblox dünyası
üzerinde Bootstrap'in yaptığı sırada çalıştırır ve `MainFrame.Visible = true` olana kadar
takip eder (`luau-drive`/`integrate` tek başına bunu göremez, çünkü menüyü görünür kılan
`Startup` modülünün gecikmeli `window:Toggle(true)` çağrısıdır).

`python3 build.py` artık kendi çıktısını doğrular: üretilen dosyadaki **10 gömülü modülün
her birini + dış loader'ı gerçek Luau derleyicisinden geçirir**, biri derlenmezse build
başarısız sayılır (`menu-port/check_build.py`). Not: `luau-web`'in `loadstring`'i hata
fırlatmaz, hata metnini **string olarak döner** — kontrol bu yüzden return tipine bakıyor.

2026-12-27 itibarıyla üçü de yeşil: Luau derleme OK, `SMOKE OK (432 instances)`,
`LUAU DRIVER: 19 passed, 0 failed`.

> **Not:** Bu testler Roblox içinde çalıştırılmadı; Lua VM'i ve Roblox API'sinin
> taklitleri (mock) üzerinden doğrulandı. Gerçek istemcide görsel/performans
> davranışı ayrıca denenmeli.
