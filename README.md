# yeniden-basliyoruz

## Menü portu: VALKYRIE

`script` (bvc.dabest 5.1) içindeki menü, **VALKYRIE** arayüzüyle (`menu-port/` altındaki
katmanlar) değiştirildi. Çıktı: `ana-script.lua`.

### Hangi dosya çalıştırılır

**`ana-script.lua`** — repodaki tek deliverable; 1.1 MB, ~34.000 satır. Kökteki eski
`ana-menu.lua` **değil**: o dosya arayüz katmanının tarihsel kaynağıdır, PR #1'den beri
bozuk (68. satıra başka bir script'in kimlik-doğrulama bloğu yapışmış) ve çalıştırılırsa
`Expected identifier when parsing expression, got 'local'` verir. Arşiv olarak
`menu-port/legacy/ana-menu.lua` altında duruyor.

```lua
-- 1.1 MB'ı panele yapıştırmak yerine uzaktan yükle:
loadstring(game:HttpGet("https://raw.githubusercontent.com/kaksks436-bit/yeniden-basliyoruz/main/ana-script.lua"))()
```

Yapıştırarak yüklüyorsan dosya başına `-- VALKYRIE: combat script running on the Valkyrie
interface.` satırını gör; o satır yoksa kopya yarım kalmış demektir.

Orijinal `Library` modülü silinmedi; `sources.Library`, `sources.ThemeManager` ve
`sources.SaveManager` yerlerinde duruyor (`lib2` / `lib3` onları kullanmaya devam ediyor).
Sadece `Main` modülünün `lib` değişkeni yeni menüye bağlandı.

### Dosyalar

| Yol | Açıklama |
| --- | --- |
| `ana-script.lua` | Deliverable — `script` + VALKYRIE menüsü. `build.py` üretir, elle düzenlenmez. |
| `menu-port/valkyrie-core.lua` | `legacy/ana-menu.lua`'dan üretilen arayüz katmanı (splice satırları çıkarılmış). |
| `menu-port/legacy/ana-menu.lua` | **Arşiv** — çalıştırılmaz; arayüzün tarihi kaynağı, 68. satırı bozuk. |
| `menu-port/build-ui.py` | `valkyrie-core.lua` → `valkyrie-ui.lua` üreteci. |
| `menu-port/valkyrie-lib.lua` | Eski `Library` API'sini karşılayan facade. |
| `menu-port/build.py` | Tüm parçaları birleştirip `script` içine yerleştirir. |
| `menu-port/redesign.py` | Arayüzün kendi metinleri: bölüm başlıkları, sözlük, ipuçları. |
| `menu-port/labels.py` | Kullanıcıya görünen her metni `script`'in kendi ifadesine çevirir, çelişkiyi raporlar (`labels-audit.txt`). |
| `menu-port/layout.py` | Sayfa/bölüm yerleşimini `script`'ten okur, kurulan menüyü o yerleşime kilitler (`layout-audit.txt`). |
| `menu-port/rename.py` | Son aşama: tanımlayıcılar, bayraklar, `sources.*` anahtarları. |
| `menu-port/check_build.py` | Yüzey bekçisi: marka/uydurma kelime taraması + modül derleme kontrolü. |
| `menu-port/boot.lua` | Gerçek menüyü mock evrende kurup sayfa/sıra/özellik paritesini doğrulayan harness. |
| `menu-port/smoke.lua` | Mock Roblox ortamında Lua 5.5 smoke harness'ı. |
| `menu-port/mock.luau` + `menu-port/luau-drive.lua` | Gerçek Luau VM (luau-web) içinde çalışan harness. |
| `.tools/parse-all.mjs` | Depodaki **her** `.lua`/`.luau` dosyasını derler; bozuk olanlar gerekçeli listede tutulur (sessizce kırık dosya birikmez). |
| `.tools/ship.sh` | Biten işi taşır: commit → push → PR → ready → merge. `--check` önce test koşumlarını çalıştırır, biri kırılırsa dokunmaz. |

### Yerleşim ve terimler

Menü, `script`'in kendi yapısıyla aynı kalmak zorunda: aynı sayfalar, aynı sırada, her bölüm
aynı sayfada ve aynı sütunda. Bu iki aşamayla garanti edilir:

* `labels.py` kullanıcıya görünen her başlığı/etiketi `script`'in kendi ifadesine çevirir ve
  hangi çağrı noktasının hangi ifadeye döndüğünü `labels-audit.txt`'ye yazar;
* `layout.py` yerleşimi `script`'ten okur (18 sayfa, 58 bölüm), kurulan menüdeki çağrı
  noktalarını bu tabloya kilitler ve beklenen listeyi `boot.lua`'nın parity bloğuna yazar.
  `boot.lua` menüyü gerçekten kurup kenar çubuğu sırası ile her sayfanın bölüm sırasını bu
  tabloyla karşılaştırır; bir sayfa eksirse, taşarsa veya sıra değişirse build düşer.

Silinen iki panel (`About bvc.dabest`, `Session activity`) kasıtlı olarak geri gelmez:
özellik değil, eski yazarın kendi tanıtım/telemetri kutularıydı.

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

### Target people (Methods listesi genişletildi)

`script` "hedefe ne yapılabilir" aksiyonlarını beş yere dağıtmıştı: Target people
(8 metod), Player auras (15), Counter-attack (7), Toy effects (6) ve Bindings
kısayolları. Hedef sayfasının **Methods** açılır listesi sadece kendi 8 maddesini
gösteriyordu; bu yüzden hedef seçip Delete Limbs / Sky / Fling / Ragdoll / Anchor /
Blob-Kick gibi şeyler yapılamıyordu.

`menu-port/target_actions.py` (build.py içinde `TARGET_ACTIONS = True`) bunu düzeltir:

- Methods listesine **14 aksiyon daha** ekler (8 orijinal + 14 = 22, aranabilir):
  Delete Limbs, Delete Legs, Delete Arms, Fling, Sky, Ragdoll, Banana Ragdoll, Grab,
  Anchor, Unstick, Teleport to Spawn, Oven, Microwave, Campfire.
- Orijinalde eklenen **7 madde siliktir** (`RETIRED_LABELS`): Kick [Slow], No Collision,
  Blob-Grab, Blob-Kill, Blob-Kick, Blob-Bring, Blob-Follow — açılır listeye veya dispatch
  gövdesine geri gelirlerse build patlar.
- `tbl12.TargetExtrasOrder` + `tbl12.TargetExtras` tablolarını üretir; her gövde
  auras / counter / toy-effect / bindings kodunun **zaten kullandığı** `tbl12.*` ve
  `tbl14.*` fonksiyonlarını çağırır (yeni icat yok).
- Dispatch'i `tbl12.ProcessPlayer` içine ekler — böylece loop kuyruğu (`tbl10.Enqueue`),
  "Apply Method Server" ve hata yutan `pcall` otomatik gelir.
- Delete Limbs için bir **Limbs to delete** seçici (dependency box) ve
  **Apply Target Methods** keybind'i ekler (seçili hedeflere tek tuşla uygular).

Etiketler ile dispatch gövdeleri aynı Python listesinden üretildiği için build
aşamasında birbirine karşı doğrulanır; biri ekserse build patlar.

Bu iş sırasında portta iki gerçek hata bulundu ve düzeltildi:

1. **Multi dropdown değeri yanlış şekildedı.** Eski kütüphane çok seçimli listelerde
   geri çağrıya **öğeyle indexlenmiş küme** verir (`Dropdown.Value[Entry.Value] = true`);
   port dizi veriyordu. Main bunu `targetMethods.Kick`, `tbl7.Auras["Sky"]` ve
   **Player nesneleriyle indexlenen `SelectedPlayers`** olarak okuduğu için hedef
   seçimi ve bütün aura/grab/toy aksiyonları sessizce çalışmazdı. Artık küme üretiliyor
   ve `Set` her iki şekli de okuyor (save dosyaları geri yüklenirken de önemli).
2. **`SpecialType = "Player"` hiç uygulanmamıştı.** "Choose players" listeleri
   `Values` vermeden oluşturulur; eski kütüphane bunları oyuncu listesinden doldurur ve
   girip çıkanlarda tazeler. Port boş liste gösterdiği için hedef seçilemiyordu — artık
   roster'dan dolduruluyor, `ExcludeLocalPlayer` ve `FormatListValue`/`FormatDisplayValue`
   destekleniyor.

### Bu tur: gereksiz satırlar, avatarlar ve admin

Beş istek birden (ekran görüntüleriyle):

1. **Keybind satırları.** "çoğu işe yaramaz gereksiz bunları kaldır" — `valkyrie-lib.lua`
   içindeki `makeKeyPicker` artık varsayılan olarak **satır çizmiyor** (`self.NoUI`), yani
   tuş ataması duruyor ama menüde bir satır işgal etmiyor. `layout.KEYBIND_SECTIONS`
   içindeki 12 bölümden 10'u `host=True`: tuşlar Combat sayfasına sessizce kaydediliyor,
   kutuları hiç inşa edilmiyor. Görünen tek kısayol kutuları **Click teleport** ve
   **Mobile buttons**. `Protection binds` bölümü tamamen kaldırıldı (handle'ı Combat'a bağlandı).
2. **Avatarlar her yerde.** Eskiden resim yuvası yalnızca satırda sayısal bir `UserId`
   bulunabilseydi çiziliyordu ve `rbxthumb://` adresi çoğu istemcide boş kalıyordu.
   Artık `SpecialType = "Player"` olan her açılır listenin her satırında bir disk var:
   satır bir Player instance'ıysa doğrudan, sadece isim yazılysa (`Ghost (@nobody)`)
   `Players:GetPlayers()` üzerinden eşleşerek `UserId` bulunuyor, hiç bulunamazsa disk
   ismin **baş harfini** gösteriyor. Resmin kendisi `GetUserThumbnailAsync` ile alınıyor
   (yield ettiği için satır beklemeden çiziliyor), `GetUserThumbnail` yedek.
   Bunu `build-ui.py` içindeki `decorateOption` yapıyor; mock'ta HTTP olmadığı için test
   de `mock.luau`'ya eklenen `GetUserThumbnailAsync` kaydı üzerinden yapılıyor.
3. **Barriers gitti.** Object tools sayfasındaki `Barriers` bölümü `SECTION_RETIRE`
   listesinde; kutu satırı da (`BARRIER_DECL`) inşa edilmiyor. Auto-teleport anahtarı ve
   durum yazısı House sayfasına taşındı, yani işlev kaybı yok.
4. **Admin komutları gerçekten çalışıyor.** İki gerçek hata vardı:
   - Yetki tablosu (`granted`) **yalnızca Give admin anahtarı çevrildiğinde** dolduruluyordu.
     Anahtar açıkken listeye eklenen (ya da sonra oyuna giren) arkadaşın `;kill ali` satırı,
     hiçbir şey söylemeden çöpe gidiyordu. Artık `sync()` komut geldikçe çalışıyor, roster
     instance **ve isim** üzerinden okunuyor, `PlayerAdded` de yeniden senkron yapıyor.
   - `tbl12.Kill` hedefi `workspace.SpawnLocation`'dan 15000 stud uzağa vurmuyor — o parça
     çoğu oyunda yok, yani komut hiç bir şey yapmadan "Ran kill" diyordu. `actions.kill`
     artık önce orijinal yolu deniyor, hedef hâlâ ayaktaysa dümdüz öldürüyor ve **sonuca
     bakarak** cevap veriyor ("... is already down.", "... could not be killed.").
   Komutun işe yaramadığı her durumda artık ekranda bir satır var; hedef karakteri yoksa
   veya komut listesinde değilse ayrı ayrı söyleniyor.
5. **Target people.** Sayfanın başlığı ve tooltip'i `layout.PAGE_RENAME` ile değişti;
   `boot.lua` buton taramasını `TARGET_PAGE` üzerinden yapıyor.

### Sonraki tur: grab kısayolları ve renk paneli

İki istek (image-22 + not):

1. **Grab & auras kısayol satırları geri geldi.** Önceki turda satırları topluca
   gizlemek hataydı: `tbl12.AddKeybind` zaten `NoUI = true` geçiyor, ama
   `Flight`/`Walkspeed`/`Noclip` gibi kendi tuşunu taşıyan switch'ler `NoUI = false`
   istiyor ve tıklanabilir olmak zorunda. Kütüphane tekrar **script'in kararına**
   uyuyor (`self.NoUI = options.NoUI == true`). Portun eklediği tek şey: kalan iki
   kısayol kutusu (`Click teleport`, `Mobile buttons`) `ShowKeybindRows` ile
   işaretleniyor ve `layout.row_keybind_boxes()` helper'ın o tek çağrısını
   çeviriyor — görülemeyen bind, atanamayan bind demektir. Eriyen 10 bölüm Combat'a
   alias'landığı için sessiz kalmaya devam ediyor.
   Kapı: `boot.lua` 10 satırın **Grab & auras** sayfasında çizildiğini, çözülen
   kutuların satır çizmediğini, `ZoomKey`'e basınca callback'in ateşlendiğini ve
   `Click TP`'nin varsayılan `Z` tuşunun satırın chip'inde göründüğünü doğruluyor.
2. **Renk paneli artık kendiliğinden kapanıyor.** Şikâyet: satır açılınca 30px'ten
   editör yüksekliğine büyüyor, başlıktaki tüm kontroller satırın **ortasına**
   anchored olduğu için chip/plaka/hex yazısı panelin altına kayıyordu ve chip
   sadece sağ altta garip bir kutu gibi duruyordu; kapatmanın tek yolu oydu.
   Düzeltme (`build-ui.py` → polish 3): başlık bandı satırın tepesinden ölçülüyor,
   bandın tamamı (`HeaderHit` + caret) editörü açıp kapatıyor, aynı anda tek editör
   açık kalıyor ve satırın dışına basılan her tıklama editörü kapatıyor.
   `luau-drive.lua` bunların her birini kilitliyor (negatif test: dış tıklama
   devre dışı bırakılınca kontrol kırılıyor).

### Hata raporlayıcı (yükleme hatası ekranda görünür)

`script`'in Bootstrap'i, `Main` içindeki bir hatayı `xpcall` ile yakalayıp **cleanup**'ı
çalıştırıyor ve sadece `warn()` ile konsola yazıyor — yani konsola bakmayan biri için
belirti şudur: **yükleme ekranı gelir, kaybolur ve menü hiç gelmez** (cleanup tüm UI'yi
yok ettiği için). `build.py` bu yüzden Bootstrap'e bağımlılıksız bir hata kutusu enjekte
eder (`menu-port/onerror.py`): hata metnini ekrana çizer, tıklayınca kapanır, 120 sn'de
kendi düşer. Kapatmak için `build.py` içinde `ON_ERROR_BOX = False`.

### Enum isimleri (gerçek Roblox'ta çıkan ilk hata)

Gerçek istemcide görülen hata:

```
rbxasset://fonts/families/GothamSSm.json is not a valid member of "Enum.Font"
  Resonance/Valkyrie:1984 function __newindex
  Resonance/Valkyrie:3767
  Resonance/ThemeManager:465 function SetDefaultTheme
  Resonance/Main:26024
```

Sebep: Roblox'ta bir enum'a **tanınmayan bir isimle** erişmek `nil` dönmez, **hata
fırlatır**. Yani `Enum.Font[x] or Enum.Font.Gotham` satırındaki fallback ölüdür. Bu
senaryoda `x`, `Font.fromEnum(Enum.Font.Gotham).Family` değeriydi — yani bir enum üye
adı değil, bir **asset yolu**. Zincir: Main sabit paletini `ThemeManager:SetDefaultTheme`
ile uygular → ThemeManager `Library.Scheme = ...` yazar → port'un `__newindex`'i
`pushPalette`'i çağırır → oradaki ham `Enum.Font[fontFace]` patlar → hata
`requireModule("Main")`'den dışarı kaçar → Bootstrap cleanup'ı çalıştırır → menü hiç
görünmez.

Üç katman düzeltildi:

1. **Port (facade):** tüm dinamik enum erişimleri `enumMember` / `fontEnum` üzerinden;
   `rbxasset://fonts/families/<X>.json` → `<X>` soyulur, `GothamSSm → Gotham` gibi
   aile takma adları çözülür, bulunamazsa `Enum.Font.Gotham`'a düşülür.
2. **Script:** `build.py`, `Enum.Font[...]` ile yapılan **6 dinamik erişimin** her birini
   modülüne enjekte ettiği `VALKYRIEFontMember(name)` helper'ına çevirir (bilinmeyen isim
   `nil` döner, hata değil). Tema dosyalarındaki `FontFace` serbest metin olduğu için
   `SetDefaultTheme`'e ayrıca açık bir fallback eklendi.
3. **Mock:** `Enum.Font` artık gerçek 53 üyeyle **strict** — bilinmeyen isimde hata
   fırlatıyor — ve `Font.fromEnum` gerçek aile yollarını (`rbxasset://fonts/families/
   GothamSSm.json`) üretiyor. Bu sayede hata sınıffı harness'te de görünüyor; düzeltmeyi
   geri alırsanız `theme pipeline` adımı **birebir bu mesajla** kırmızıya dönüyor.

### İkinci gerçek istemci hatası: EnumType'ın kendi özelliği yok

İlk düzeltme sonrası hata kutusu bu sefer portun kendi helper'ını gösterdi:

```
Name is not a valid member of "Enum.Font"
  Resonance/Valkyrie:1963 function enumMember
  Resonance/Valkyrie:3770 function CreateWindow
```

Sebep: `enumMember` cache anahtarını `tostring(enumType.Name)` ile kuruyordu. Roblox'ta bir
**EnumType** bir EnumItem değildir; `Name`/`Value`/`EnumType` özelliği yoktur ve bu isimdeki
bir indeks **üye araması** olarak çözümlenir, yani hata fırlatır. Mock'un enum tipi ham bir
`Name = name` alanı taşıdığı için `__index`'e hiç ulaşmıyordu; harness bunu göremedi. İki
hatanın ortak dersi: **mock'un sadakati, testlerin yakalayabildiği hata sayısının tavanıdır.**

- `enumMember(enumName, enumType, name)` artık enum'un adını **düz string** parametre olarak
  alıyor ve enum'a hiç sormuyor; bulunan değeri `typeof(member) == "EnumItem"` ile doğruluyor.
- Mock: EnumType'ın ham `Name` alanı kaldırıldı ve `Name`/`Value`/`EnumType` indeksleri gerçek
  Roblox gibi patlıyor. `luau-drive.lua` bu semantiği de sabitliyor (ham alan geri gelirse
  sürücü lane'i kırmızıya dönüyor — doğrulandı).
- `build.py`'ye **font audit** aşaması eklendi: port ve üretilen script içindeki her statik
  `Enum.Font.<X>` adı Roblox'un gerçek 53 üyeli Font enumuna karşı kontrol ediliyor (mock'un
  listesiyle aynı kaynak); yani bir yazım hatası artık derleme kapısında yakalanıyor.
- `VALKYRIEFontMember` helper'ı da `typeof(member) == "EnumItem"` kontrolüyle sertleştirildi:
  `FontFace = "GetEnumItems"` gibi bir değer metod nesnesi döndürüp `Font.fromEnum`'u
  patlatamasın.

Ayrıca `menu-port/integrate.lua`daki `ThemeManager:SetDefaultTheme survives the facade`
adımı, kullanıcının hatasındaki tam zinciri (ThemeManager → facade → font) test ediyor.

### Doğrulama

```sh
# 1) Gerçek Luau derleyicisiyle sözdizimi kontrolü (tüm gömülü modüller + dış loader)
python3 .tools/extract-sources.py ana-script.lua /tmp/merged
node .tools/luau-check.mjs ana-script.lua ana-script /tmp/merged/*.luau

# 2) Depodaki tüm lua/luau dosyaları derleniyor mu (arşiv hariç)
node .tools/parse-all.mjs

# 3) Lua 5.5 (lupa) smoke harness — 19 adım (menu-port/ içinden çalışır)
cd menu-port && /tmp/luav/bin/python3 ../.tools/runsmoke.py   # valkyrie.lua + smoke.lua

# 4) Gerçek Luau VM çalıştırmaları (node .tools/compose.mjs)
node .tools/compose.mjs             # facade + UI: 22 adım
node .tools/compose.mjs --integrate # gerçek Presentation/Startup/Neon/ThemeManager + facade: 12 adım
node .tools/compose.mjs --boot      # tüm Main modülü, Bootstrap gibi; menü inşa edilmeli
```

Üç Luau harness'ı da (`boot`, `drive`, `integrate`) başarısız kontrol varsa **hata fırlatır**:
`compose.mjs` Lua'nın dönüş değerini göremediği için exit kodu tek yol — böylece
`.tools/ship.sh --check` kırık bir işi gerçekten durdurabiliyor (test edildi: zorlanmış
bir FAIL üçünde de exit 1 veriyor, yeşilken 0).

`--boot` en kapsamlısı: `script`'in 26.000 satırlık `Main` modülünü mock Roblox dünyası
üzerinde Bootstrap'in yaptığı sırada çalıştırır ve `MainFrame.Visible = true` olana kadar
takip eder (`luau-drive`/`integrate` tek başına bunu göremez, çünkü menüyü görünür kılan
`Startup` modülünün gecikmeli `window:Toggle(true)` çağrısıdır).

`python3 build.py` artık kendi çıktısını doğrular: üretilen dosyadaki **10 gömülü modülün
her birini + dış loader'ı gerçek Luau derleyicisinden geçirir**, biri derlenmezse build
başarısız sayılır (`menu-port/check_build.py`). Not: `luau-web`'in `loadstring`'i hata
fırlatmaz, hata metnini **string olarak döner** — kontrol bu yüzden return tipine bakıyor.

2026-12-27 itibarıyla hepsi yeşil: Luau derleme OK (9 modül + loader),
`node .tools/parse-all.mjs` → 12 dosya (1 arşiv atlandı), `SMOKE OK (485 instances)`,
`LUAU DRIVER: 23 passed, 0 failed (893 instances)`, `INTEGRATION: 12 passed, 0 failed` ve
`VERDICT: MENU BUILT | checks 54/54` — `--boot` yüzeyi: **19 sayfa, 57 bölüm, 449 seçenek,
5 tab paneli**; sayfa sayısı ve sırası `script`'in kendi değeriyle karşılaştırılır
(target actions dispatch + font/enum hattı dahil). Derleme kapısı ayrıca iki şeyi daha
doğruluyor: 7 dinamik `Enum.Font` erişiminin hepsinin guard'a bağlandığı ve porttaki her
statik `Enum.Font.<X>` adının gerçek Roblox üyesi olduğu.

> **Not:** Bu testler Roblox içinde çalıştırılmadı; Lua VM'i ve Roblox API'sinin
> taklitleri (mock) üzerinden doğrulandı. Gerçek istemcide görsel/performans
> davranışı ayrıca denenmeli.

`--boot` ayrıca iki gerçek-istemci sınıfını da kilitliyor: (1) arayüz bir Instance'a
olmayan bir üye yazıyor/okuyorsa (`SearchCaption is not a valid member of TextButton`)
test kırılıyor — `mock.luau`'daki `MockMemberAudit` bunu sayıyor; (2) `instance.ChildName`
artık Roblox gibi gerçek çocuğu döndürüyor, önceden phantom düğüme yazdığı için bu sınıf
hata testte görünmüyordu.
