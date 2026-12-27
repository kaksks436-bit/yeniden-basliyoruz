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

### Üretme

```sh
cd menu-port && python3 build.py
```

### Doğrulama

```sh
# 1) Gerçek Luau derleyicisiyle sözdizimi kontrolü (tüm gömülü modüller + dış loader)
python3 .tools/extract-sources.py ana-script.lua /tmp/merged
node .tools/luau-check.mjs ana-script.lua ana-script /tmp/merged/*.luau

# 2) Lua 5.5 (lupa) smoke harness — 19 adım
cd menu-port && /tmp/luav/bin/python -c \
  'from lupa import LuaRuntime; LuaRuntime().execute(open("smoke.lua").read())'

# 3) Gerçek Luau VM çalıştırması — mock Roblox DOM'u üzerinde modül + facade
node .tools/run-luau.mjs
```

2026-12-27 itibarıyla üçü de yeşil: Luau derleme OK, `SMOKE OK (432 instances)`,
`LUAU DRIVER: 19 passed, 0 failed`.

> **Not:** Bu testler Roblox içinde çalıştırılmadı; Lua VM'i ve Roblox API'sinin
> taklitleri (mock) üzerinden doğrulandı. Gerçek istemcide görsel/performans
> davranışı ayrıca denenmeli.
