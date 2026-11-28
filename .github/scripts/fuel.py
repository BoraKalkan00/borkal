"""Alpet sayfasından KKTC akaryakıt fiyatını okur.
Sadece sayfadaki tarih mevcut kayıttan YENİ ise ve fiyat makul aralıktaysa
(mevcut fiyatın %60'ı ile %160'ı arası) app/fuel.json güncellenir.
Aksi halde hiçbir şey değişmez (bayat ya da hatalı veri uygulamaya girmez)."""
import json, re, sys, urllib.request, datetime
P = "app/fuel.json"
cur = json.load(open(P, encoding="utf-8"))
try:
    html = urllib.request.urlopen(urllib.request.Request(
        "https://alpetkibris.com/akaryakit-fiyatlari",
        headers={"User-Agent": "Mozilla/5.0 (Borkal fuel check)"}), timeout=30).read().decode("utf-8", "ignore")
except Exception as e:
    print("Kaynağa ulaşılamadı:", e); sys.exit(0)
m = re.search(r"Tarih:\s*(\d{2})-(\d{2})-(\d{4})", html)
def price(label):
    x = re.search(label + r"\s*</div>\s*<div[^>]*>\s*([\d.,]+)\s*TL", html, re.I)
    return float(x.group(1).replace(",", ".")) if x else None
if not m:
    print("Tarih bulunamadı"); sys.exit(0)
d = f"{m.group(3)}-{m.group(2)}-{m.group(1)}"
b95, b98, dz = price(r"Kur.unsuz 95"), price(r"Kur.unsuz 98"), price(r"Euro Diesel")
print("Kaynak:", d, b95, b98, dz, "| mevcut:", cur["tarih"], cur["benzin95"])
cur["kontrol"] = datetime.date.today().isoformat()
if d <= cur["tarih"] or not b95 or not (0.6 * cur["benzin95"] <= b95 <= 1.6 * cur["benzin95"]):
    print("Güncelleme yok (kaynak eski ya da fiyat makul değil)")
else:
    cur.update(benzin95=b95, benzin98=b98 or cur["benzin98"], dizel=dz or cur["dizel"], tarih=d,
               kaynak=f"Alpet fiyat listesi ({m.group(1)}.{m.group(2)}.{m.group(3)})")
    print("GÜNCELLENDİ:", b95)
json.dump(cur, open(P, "w", encoding="utf-8"), ensure_ascii=False, indent=2)
