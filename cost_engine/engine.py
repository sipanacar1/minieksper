"""
Araç Hasar Ön Değerlendirme — Maliyet Motoru v3 (Python referans uygulaması)
==========================================================================
CSE492 Bitirme Projesi — Visual Anomaly Detection on Edge Devices

Bu dosya maliyet kurallarının REFERANS uygulamasıdır. Mobil uygulamadaki Dart
motoru aynı kuralları uygular; ikisi `tests/test_vectors.json` ile birebir
karşılaştırılır. Tüm fiyat/işçilik verisi `data/cost_db_v3.json` içindedir
(her satırda kaynak ve güven etiketi var); bu dosyada sabit fiyat YOKTUR.

Akış (parça başına):
  tespitler (sınıf, güven, maske oranı, şekil) + eksperin seçtiği parça/taraf
  → sınıf grubu bazında şiddet → işlem kararı → bileşen maliyetleri
  → onarım/değişim karşılaştırması → en kapsamlı işlem seçilir
  → model belirsizliğine göre genişletilmiş aralık
Rapor: parça kalemleri + KDV dahil toplam + mevzuat bayrakları + uyarılar.
"""
from __future__ import annotations

import json
import math
import os
from typing import Dict, List, Optional, Tuple

DB_PATH = os.path.join(os.path.dirname(__file__), "data", "cost_db_v3.json")

Range = Tuple[float, float]

ISLEM_TR = {
    "degisim": "Parça değişimi",
    "panel_boya": "Panel boyama",
    "lokal_boya": "Lokal boya",
    "rotus": "Rötuş / pasta",
    "pdr_kucuk": "Boyasız göçük düzeltme (≤3 cm)",
    "pdr_orta": "Boyasız göçük düzeltme (3–8 cm)",
    "pdr_buyuk": "Boyasız göçük düzeltme (8+ cm)",
    "kaporta_kucuk": "Kaporta düzeltme + boya (küçük)",
    "kaporta_standart": "Kaporta düzeltme + macun + boya (standart)",
    "kaporta_agir": "Kaporta düzeltme + boya (ağır)",
    "plastik_tamir": "Plastik kaynak/onarım + boya",
    "isitma_form": "Isıtarak form düzeltme (plastik)",
    "cam_recine": "Cam reçine onarımı",
    "alt_parca_degisim": "Alt parça / aksesuar değişimi",
}

# Bir parçada birden çok işlem çıkarsa önceliği belirleyen "kapsam" sırası
# (değişim her şeyi kapsar; panel boya lokal boyayı kapsar ...)
ISLEM_KAPSAM = {
    "degisim": 100, "kaporta_agir": 80, "plastik_tamir": 70, "kaporta_standart": 60,
    "panel_boya": 55, "pdr_buyuk": 50, "kaporta_kucuk": 40, "lokal_boya": 35,
    "pdr_orta": 30, "isitma_form": 20, "pdr_kucuk": 20, "cam_recine": 15, "rotus": 10,
    "alt_parca_degisim": 5,  # diğer işlemlere EKLENİR (bkz. assess_part)
}


def load_db(path: str = DB_PATH) -> dict:
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def _r10(x: float) -> int:
    """10 TL'ye yuvarla (Dart: (x / 10).round() * 10 ile aynı; .5 sıfırdan uzağa)."""
    v = x / 10.0
    return int(math.floor(v + 0.5) if v >= 0 else -math.floor(-v + 0.5)) * 10


def _add(a: Optional[Range], b: Optional[Range]) -> Range:
    a = a or (0.0, 0.0)
    b = b or (0.0, 0.0)
    return (a[0] + b[0], a[1] + b[1])


def _mid(r: Range) -> float:
    return (r[0] + r[1]) / 2.0


# ----------------------------------------------------------------------
# Şekil özellikleri (maske → uzama, doluluk) — Dart'ta aynı formül
# ----------------------------------------------------------------------
def mask_features(mask) -> Dict[str, float]:
    """İkili maske (2B dizi/list) → {'oran', 'uzama', 'doluluk'}.

    uzama  = sqrt(λ1/λ2): piksel koordinatlarının kovaryansının özdeğer oranı
    doluluk = alan / (ana eksenlerde hizalı çevreleyen dikdörtgen alanı)
    """
    import numpy as np
    m = np.asarray(mask).astype(bool)
    h, w = m.shape
    ys, xs = np.nonzero(m)
    n = len(xs)
    if n == 0:
        return {"oran": 0.0, "uzama": 1.0, "doluluk": 1.0}
    oran = n / float(h * w)
    if n < 3:
        return {"oran": oran, "uzama": 1.0, "doluluk": 1.0}
    x = xs - xs.mean()
    y = ys - ys.mean()
    sxx, syy, sxy = (x * x).mean(), (y * y).mean(), (x * y).mean()
    tr, det = sxx + syy, sxx * syy - sxy * sxy
    disc = math.sqrt(max(tr * tr / 4 - det, 0.0))
    l1, l2 = tr / 2 + disc, max(tr / 2 - disc, 1e-9)
    uzama = math.sqrt(l1 / l2)
    theta = 0.5 * math.atan2(2 * sxy, sxx - syy)
    c, s = math.cos(theta), math.sin(theta)
    u = x * c + y * s
    v = -x * s + y * c
    rect = (u.max() - u.min() + 1) * (v.max() - v.min() + 1)
    doluluk = min(1.0, n / rect)
    return {"oran": oran, "uzama": uzama, "doluluk": doluluk}


# ----------------------------------------------------------------------
# Motor
# ----------------------------------------------------------------------
class CostEngine:
    def __init__(self, db: Optional[dict] = None):
        self.db = db or load_db()
        self.kdv = 1.0 + self.db["meta"]["kdv_orani"]

    # ---------- araç ----------
    def resolve_vehicle(self, arac: dict) -> dict:
        """Eksik alanları varsayılanla doldur, model → fiyat grubu."""
        v = {
            "model": None, "fiyat_grubu": None, "yil": None, "far_tipi": "bilinmiyor",
            "boya": "metalik", "parca_tercihi": "yan_sanayi", "servis": "esnaf", "rayic": None,
        }
        v.update({k: val for k, val in arac.items() if val is not None})
        model = v["model"]
        if model and model not in self.db["araclar"]:
            low = model.strip().lower()
            for name, info in self.db["araclar"].items():
                if low == name.lower() or low in info["takma_adlar"]:
                    model = name
                    break
            else:
                model = None
        v["model"] = model
        if model:
            v["fiyat_grubu"] = self.db["araclar"][model]["fiyat_grubu"]
        if not v["fiyat_grubu"]:
            v["fiyat_grubu"] = "yerli"
        return v

    def _yas_carpani(self, yil: Optional[int]) -> float:
        yc = self.db["yedek_tablo"]["yas_carpani"]
        if not yil:
            return 1.0
        yas = 2026 - int(yil)
        if yas <= 3:
            return yc["0-3"]
        if yas <= 6:
            return yc["4-6"]
        if yas <= 10:
            return yc["7-10"]
        return yc["10+"]

    # ---------- parça fiyatı ----------
    def _find_entry(self, model, parca, tip, varyant=None):
        cands = [e for e in self.db["parca_fiyatlari"]
                 if e["model"] == model and e["parca"] == parca and e["tip"] == tip]
        if parca == "on_far" and varyant and varyant != "bilinmiyor":
            exact = [e for e in cands if e.get("varyant") == varyant]
            if exact:
                return exact[0]
            cands = [e for e in cands if e.get("varyant") is None]
        if parca == "on_far" and len(cands) > 1:
            # far tipi bilinmiyor ve birden çok varyant var → tüm varyantları kapsayan aralık
            return {**cands[0], "varyant": None, "min": min(e["min"] for e in cands),
                    "max": max(e["max"] for e in cands), "guven": "aralik",
                    "kaynak": "Far tipi bilinmiyor; varyantların birleşik aralığı: " + " | ".join(e["kaynak"] for e in cands)}
        return cands[0] if cands else None

    def _entry_range(self, e) -> Range:
        k = 1.0 if e.get("kdv_dahil", True) else self.kdv
        return (e["min"] * k, e["max"] * k)

    def part_price(self, v: dict, parca: str) -> dict:
        """Parça bedeli (KDV dahil). Döner: {aralik, guven, kaynak, montaj_dahil}"""
        db = self.db
        orijinal = v["parca_tercihi"] == "orijinal"
        model = v["model"]
        far = v["far_tipi"]
        malz = db["parcalar"][parca]["malzeme"]

        if model:
            e = self._find_entry(model, parca, "orijinal" if orijinal else "yan_sanayi", far)
            if e:
                return {"aralik": self._entry_range(e), "guven": e["guven"], "kaynak": e["kaynak"],
                        "url": e.get("url"), "montaj_dahil": e.get("montaj_dahil", False)}
            if orijinal and parca != "on_far":  # orijinal yok → yan sanayi × orijinal çarpanı
                e = self._find_entry(model, parca, "yan_sanayi", far)
                if e:
                    oc = db["yedek_tablo"]["orijinal_carpani"][v["fiyat_grubu"]]
                    lo, hi = self._entry_range(e)
                    return {"aralik": (lo * oc["min"], hi * oc["max"]), "guven": "tahmin",
                            "kaynak": f"Yan sanayi fiyatı × orijinal çarpanı ({oc['min']}–{oc['max']}); {e['kaynak']}",
                            "url": e.get("url"), "montaj_dahil": e.get("montaj_dahil", False)}

        # --- yedek tablo ---
        yt = db["yedek_tablo"]
        if malz == "cam":
            key = {"on_cam": "on_cam_orijinal" if orijinal else "on_cam_esdeger",
                   "arka_cam": "arka_cam", "yan_cam": "yan_cam"}[parca]
            c = yt["cam"][key]
            return {"aralik": (float(c["min"]), float(c["max"])), "guven": "aralik",
                    "kaynak": f"Genel oto cam piyasası ({yt['cam']['_dayanak']})", "url": None,
                    "montaj_dahil": True}
        grup = v["fiyat_grubu"]
        yas = self._yas_carpani(v["yil"])
        if parca == "on_far":
            ft = yt["far"][grup]
            key = "orijinal" if orijinal else far
            lo, hi = ft[key][0] * yas, ft[key][1] * yas
            kaynak = (f"TAHMİN: {grup} grubu far tablosu [{key}] ({ft['dayanak']})"
                      + (f" × yaş çarpanı {yas}" if yas != 1.0 else ""))
            return {"aralik": (lo, hi), "guven": "tahmin", "kaynak": kaynak, "url": None, "montaj_dahil": False}
        band = yt["tampon_bandi_yan_sanayi"][grup]
        oran = yt["parca_orani"][parca]
        lo, hi = band["min"] * oran * yas, band["max"] * oran * yas
        kaynak = (f"TAHMİN: {grup} grubu tampon bandı ({band['dayanak']}) × parça oranı {oran}"
                  + (f" × yaş çarpanı {yas}" if yas != 1.0 else ""))
        if orijinal:
            oc = yt["orijinal_carpani"][grup]
            lo, hi = lo * oc["min"], hi * oc["max"]
            kaynak += f" × orijinal çarpanı {oc['min']}–{oc['max']}"
        return {"aralik": (lo, hi), "guven": "tahmin", "kaynak": kaynak, "url": None, "montaj_dahil": False}

    # ---------- işçilik bileşenleri ----------
    def _paint(self, v, parca) -> Optional[Range]:
        bs = self.db["parcalar"][parca]["boya_sinifi"]
        if not bs:
            return None
        p = self.db["iscilik"]["panel_boya"][bs][v["boya"]]
        return (float(p), p * 1.2)

    def _replace_labor(self, v, parca) -> Range:
        info = self.db["parcalar"][parca]
        if info["degisim_sabit"]:
            lo, hi = info["degisim_sabit"]
            return (float(lo), float(hi))
        if info["degisim_saat"]:
            ucret = self.db["iscilik"]["saatlik_ucret"][v["servis"]]["tl"]
            return (info["degisim_saat"][0] * ucret, info["degisim_saat"][1] * ucret)
        return (0.0, 0.0)

    def op_cost(self, v: dict, parca: str, islem: str) -> dict:
        """Bir işlemin bileşen maliyetleri. Döner: {iscilik, parca, boya, toplam, kaynak, guven}"""
        isc = self.db["iscilik"]
        res = {"iscilik": None, "parca": None, "boya": None, "kaynak": [], "guven": "aralik"}
        if islem == "degisim":
            pp = self.part_price(v, parca)
            res["parca"] = pp["aralik"]
            res["kaynak"].append(pp["kaynak"])
            res["guven"] = pp["guven"]
            if not pp["montaj_dahil"]:
                res["iscilik"] = self._replace_labor(v, parca)
                res["boya"] = self._paint(v, parca)  # yeni gövde parçası boyanır
        elif islem == "panel_boya":
            res["boya"] = self._paint(v, parca)
        elif islem == "lokal_boya":
            lo, hi = isc["lokal_boya"][v["boya"]]
            panel = self._paint(v, parca)
            if panel:  # lokal boya, aynı parçanın tam boyasından pahalı olamaz
                lo, hi = min(lo, panel[0]), min(hi, panel[1])
            res["boya"] = (float(lo), float(hi))
        elif islem == "rotus":
            res["boya"] = (float(isc["rotus"]["min"]), float(isc["rotus"]["max"]))
        elif islem.startswith("pdr_"):
            lo, hi = isc["pdr"][islem[4:]]
            res["iscilik"] = (float(lo), float(hi))
        elif islem == "isitma_form":
            lo, hi = isc["pdr"]["kucuk"]
            res["iscilik"] = (float(lo), float(hi))
            res["guven"] = "tahmin"
        elif islem.startswith("kaporta_"):
            lo, hi = isc["kaporta_boya"][islem[8:]]
            res["iscilik"] = (float(lo), float(hi))
        elif islem == "plastik_tamir":
            res["iscilik"] = (float(isc["plastik_tamir"]["min"]), float(isc["plastik_tamir"]["max"]))
            res["boya"] = self._paint(v, parca)
            res["guven"] = "tahmin"
        elif islem == "alt_parca_degisim":
            # Küçük aksam (dodik, ızgara, sis farı, davlumbaz...): parça bandı + kısa montaj işçiliği
            ap = self.db["yedek_tablo"]["alt_parca"]
            b = ap["orijinal" if v["parca_tercihi"] == "orijinal" else "yan_sanayi"]
            res["parca"] = (float(b["min"]), float(b["max"]))
            ucret = self.db["iscilik"]["saatlik_ucret"][v["servis"]]["tl"]
            res["iscilik"] = (ap["montaj_saat"][0] * ucret, ap["montaj_saat"][1] * ucret)
            res["kaynak"].append(ap["_dayanak"])
        elif islem == "cam_recine":
            res["iscilik"] = (float(isc["cam_recine"]["min"]), float(isc["cam_recine"]["max"]))
        else:
            raise ValueError(islem)
        res["toplam"] = _add(_add(res["iscilik"], res["parca"]), res["boya"])
        return res

    # ---------- şiddet ve karar ----------
    def severity(self, oran: float) -> str:
        s = self.db["siddet"]
        if oran < s["hafif_max"]:
            return "hafif"
        if oran < s["orta_max"]:
            return "orta"
        return "agir"

    def surface_subtype(self, uzama: Optional[float], doluluk: Optional[float]) -> str:
        s = self.db["siddet"]
        if uzama is None and doluluk is None:
            return "belirsiz"
        if (uzama or 1.0) >= s["cizik_uzama_min"] or (doluluk if doluluk is not None else 1.0) <= s["cizik_doluluk_max"]:
            return "cizik"
        return "gocuk"

    def decide(self, sinif: str, malz: str, siddet: str, alt_tip: str,
               kapsam: str = "alt_parca") -> Tuple[Optional[str], List[str], List[str]]:
        """→ (ana işlem | None, alternatifler, notlar)"""
        notlar: List[str] = []
        if sinif == "broken_glass":
            if malz == "cam":
                return ("cam_recine" if siddet == "hafif" else "degisim"), ["degisim"] if siddet == "hafif" else [], \
                    ["Reçine onarımı yalnızca ≤1 cm iz / ≤10 cm çatlakta mümkündür (eksper teyidi)."] if siddet == "hafif" else []
            if malz == "aydinlatma":
                sinif = "broken_light"
            else:
                return None, [], ["Kırık cam tespiti seçilen parçayla uyumsuz; maliyete katılmadı, eksper kontrol etmeli."]
        if sinif == "broken_light":
            if malz == "aydinlatma":
                return "degisim", [], ["Far/stop camının tek başına değişimi kaynaklarda doğrulanmadı; komple ünite değişimi varsayıldı."]
            return None, [], ["Kırık far tespiti seçilen parçayla uyumsuz; maliyete katılmadı, eksper kontrol etmeli."]
        if sinif == "lost_parts":
            # Eksper seçer: küçük aksam mı (varsayılan), parçanın tamamı mı?
            if kapsam == "panel":
                return "degisim", [], ["Eksik parça: eksper parçanın tamamının değişeceğini belirtti."]
            return "alt_parca_degisim", ["degisim"], ["Eksik parça küçük bir aksam (dodik, ızgara, kapak, braket) kabul edildi; parçanın tamamıysa eksper 'Panelin tamamı' seçmeli."]
        if sinif == "punctured":
            if malz in ("aydinlatma", "cam", "ayna"):
                return "degisim", [], notlar
            if malz == "plastik":
                return ("plastik_tamir", ["degisim"], notlar) if siddet != "agir" else ("degisim", [], notlar)
            return ("kaporta_standart", ["degisim"], notlar) if siddet == "hafif" else ("degisim", ["kaporta_agir"], notlar)
        if sinif == "surface_damage":
            if malz == "aydinlatma":
                return "degisim", [], notlar
            if malz == "cam":
                return ("cam_recine", ["degisim"], notlar) if siddet == "hafif" else ("degisim", [], notlar)
            if malz == "ayna":
                return ("lokal_boya", ["degisim"], ["Sadece ayna kapağı boyası varsayıldı."]) if siddet == "hafif" else ("degisim", [], notlar)
            if alt_tip == "belirsiz":
                alt_tip = "gocuk"
                notlar.append("Hasar tipi (çizik/göçük) belirlenemedi; göçük kabul edildi.")
            if alt_tip == "cizik":
                return {"hafif": ("rotus", ["lokal_boya"]), "orta": ("lokal_boya", ["panel_boya"]),
                        "agir": ("panel_boya", ["degisim"])}[siddet] + (notlar,)
            if malz == "plastik":
                return {"hafif": ("isitma_form", ["plastik_tamir"]), "orta": ("plastik_tamir", ["degisim"]),
                        "agir": ("degisim", ["plastik_tamir"])}[siddet] + (notlar,)
            notlar.append("Boyasız göçük düzeltme sadece boya çatlamamış ve panel arkasına erişim varsa uygulanabilir.")
            return {"hafif": ("pdr_kucuk", ["kaporta_kucuk"]), "orta": ("pdr_orta", ["kaporta_standart"]),
                    "agir": ("kaporta_agir", ["degisim"])}[siddet] + (notlar,)
        raise ValueError(sinif)

    # ---------- parça kalemi ----------
    def assess_part(self, v: dict, kalem: dict) -> dict:
        parca = kalem["parca"]
        pinfo = self.db["parcalar"][parca]
        malz = pinfo["malzeme"]
        guv = self.db["model_guvenilirligi"]

        # sınıf bazında grupla
        gruplar: Dict[str, List[dict]] = {}
        for t in kalem.get("tespitler", []):
            gruplar.setdefault(t["sinif"], []).append(t)

        adaylar = []
        notlar: List[str] = []
        override = kalem.get("siddet_override")  # eksperin şiddet düzeltmesi (varsa)
        for sinif, ts in gruplar.items():
            oran = min(1.0, sum(t.get("oran", 0.0) for t in ts))
            siddet = override or self.severity(oran)
            alt_tip = "yok"
            if sinif == "surface_damage":
                duzeltme = next((t["alt_tip"] for t in ts if t.get("alt_tip")), None)
                if duzeltme:
                    alt_tip = duzeltme
                else:
                    agirlik = sum(t.get("oran", 0.0) for t in ts) or 1.0
                    uz = [t.get("uzama") for t in ts]
                    do = [t.get("doluluk") for t in ts]
                    uzama = None if all(x is None for x in uz) else \
                        sum((t.get("uzama") or 1.0) * t.get("oran", 0.0) for t in ts) / agirlik
                    doluluk = None if all(x is None for x in do) else \
                        sum((t.get("doluluk") if t.get("doluluk") is not None else 1.0) * t.get("oran", 0.0) for t in ts) / agirlik
                    alt_tip = self.surface_subtype(uzama, doluluk)
            kapsam = "panel" if any(t.get("kapsam") == "panel" for t in ts) else "alt_parca"
            islem, alternatifler, n = self.decide(sinif, malz, siddet, alt_tip, kapsam)
            notlar.extend(n)
            if islem is None:
                continue
            maliyet = self.op_cost(v, parca, islem)
            # onarım ≥ değişim ise değişim öner (doğrudan karşılaştırma)
            if islem not in ("degisim", "alt_parca_degisim") and malz in ("metal", "plastik"):
                deg = self.op_cost(v, parca, "degisim")
                if _mid(maliyet["toplam"]) >= _mid(deg["toplam"]):
                    notlar.append(f"{ISLEM_TR[islem]} maliyeti değişimden düşük değil → değişim önerildi.")
                    alternatifler = [islem] + [a for a in alternatifler if a != "degisim"]
                    islem, maliyet = "degisim", deg
            r = guv[sinif] * max(t.get("guven", 1.0) for t in ts)
            adaylar.append({"sinif": sinif, "oran": oran, "siddet": siddet, "alt_tip": alt_tip,
                            "islem": islem, "alternatifler": alternatifler, "maliyet": maliyet, "r": r})

        base = {"parca": parca, "parca_ad": pinfo["ad"], "taraf": kalem.get("taraf"),
                "tespit_sayisi": len(kalem.get("tespitler", []))}
        if not adaylar:
            return {**base, "islem": None, "toplam": [0, 0], "toplam_genis": [0, 0],
                    "notlar": notlar or ["Bu fotoğrafta hasar tespit edilmedi."]}

        # en kapsamlı işlem; eşitse pahalı olan
        sec = max(adaylar, key=lambda a: (ISLEM_KAPSAM[a["islem"]], _mid(a["maliyet"]["toplam"])))
        m = sec["maliyet"]
        # Alt parça değişimi panelin onarım/boyasından ayrı bir iştir: değişim yoksa üstüne eklenir
        alt = next((a for a in adaylar if a["islem"] == "alt_parca_degisim"), None)
        ek_ad = ""
        if alt and sec is not alt and sec["islem"] != "degisim":
            am = alt["maliyet"]
            m = {**m, "parca": _add(m["parca"], am["parca"]), "iscilik": _add(m["iscilik"], am["iscilik"]),
                 "toplam": _add(m["toplam"], am["toplam"]), "kaynak": m["kaynak"] + am["kaynak"]}
            notlar.append("Eksik alt parçanın değişimi bu kaleme eklendi.")
            ek_ad = " + alt parça değişimi"
        g = self.db["belirsizlik"]["genisletme"] * (1.0 - sec["r"])
        lo, hi = m["toplam"]
        genis = (lo * (1 - g), hi * (1 + g))
        rr = lambda x: None if x is None else [_r10(x[0]), _r10(x[1])]
        return {
            **base,
            "siniflar": sorted(gruplar.keys()),
            "belirleyici_sinif": sec["sinif"],
            "oran": round(sec["oran"], 4),
            "siddet": sec["siddet"],
            "siddet_kaynagi": "eksper" if override else "model",
            "alt_tip": sec["alt_tip"],
            "islem": sec["islem"],
            "islem_ad": ISLEM_TR[sec["islem"]] + ek_ad,
            "alternatifler": [ISLEM_TR[a] for a in sec["alternatifler"]],
            "iscilik": rr(m["iscilik"]),
            "parca_bedeli": rr(m["parca"]),
            "boya": rr(m["boya"]),
            "toplam": rr(m["toplam"]),
            "toplam_genis": rr(genis),
            "model_guvenilirligi": round(sec["r"], 3),
            "fiyat_guveni": m["guven"],
            "fiyat_kaynagi": m["kaynak"],
            "notlar": notlar,
        }

    # ---------- rapor ----------
    def assess(self, arac: dict, kalemler: List[dict]) -> dict:
        v = self.resolve_vehicle(arac)
        sonuc = [self.assess_part(v, k) for k in kalemler]
        tmin = sum(k["toplam"][0] for k in sonuc)
        tmax = sum(k["toplam"][1] for k in sonuc)
        gmin = sum(k["toplam_genis"][0] for k in sonuc)
        gmax = sum(k["toplam_genis"][1] for k in sonuc)
        mv = self.db["mevzuat"]
        bayraklar = []
        if gmax > mv["eksper_zorunlu_tl"]:
            bayraklar.append(f"Tahmini üst sınır {mv['eksper_zorunlu_tl']:,} TL'yi aşıyor: trafik sigortasında EKSİST üzerinden eksper ataması zorunlu.".replace(",", "."))
        if v.get("rayic"):
            orta = (tmin + tmax) / 2
            if orta > v["rayic"] * mv["tam_hasar_orani"]:
                bayraklar.append("Tahmini onarım bedeli rayiç değeri aşıyor: tam hasar (pert) değerlendirmesi gerekebilir.")
            elif orta > v["rayic"] * mv["agir_hasar_orani"]:
                bayraklar.append("Tahmini onarım bedeli rayiç değerin %60'ını aşıyor: ağır hasar eşiği kontrolü gerekli.")
        uyarilar = [
            "Bu bir ön değerlendirmedir; kesin tespit ruhsatlı sigorta eksperi tarafından yapılır.",
            "Fotoğraftan görülemeyen hasarlar (tampon/panel arkası braketler, sensörler, şasi) söküm sonrası ortaya çıkabilir.",
            "Şiddet eşikleri ve tamir yöntemi kuralları sezgiseldir; gerçek eksper verisiyle kalibre edilmemiştir.",
        ]
        if any(k.get("fiyat_guveni") == "tahmin" for k in sonuc):
            uyarilar.append("Bazı fiyatlar kaynakta bulunamadığı için oran/çarpanla tahmin edilmiştir ('tahmin' etiketli kalemler).")
        return {
            "surum": self.db["meta"]["surum"],
            "arac": v,
            "kalemler": sonuc,
            "toplam_kdv_dahil": [tmin, tmax],
            "toplam_genis_kdv_dahil": [gmin, gmax],
            "bayraklar": bayraklar,
            "uyarilar": uyarilar,
        }


def format_report(rapor: dict) -> str:
    """Türkçe metin rapor (konsol / tez eki için)."""
    tl = lambda r: f"{r[0]:,.0f} – {r[1]:,.0f} TL".replace(",", ".")
    a = rapor["arac"]
    out = ["=" * 64, "  ARAÇ HASAR ÖN DEĞERLENDİRME RAPORU (maliyet motoru v" + rapor["surum"] + ")", "=" * 64,
           f"Araç: {a['model'] or '(listede yok)'} | grup: {a['fiyat_grubu']} | yıl: {a['yil']} | far: {a['far_tipi']}",
           f"Boya: {a['boya']} | parça: {a['parca_tercihi']} | servis: {a['servis']}", "-" * 64]
    for k in rapor["kalemler"]:
        taraf = f" ({k['taraf']})" if k.get("taraf") else ""
        out.append(f"\n▸ {k['parca_ad']}{taraf}")
        if not k["islem"]:
            out += [f"   {n}" for n in k["notlar"]]
            continue
        out.append(f"   Hasar: {', '.join(k['siniflar'])} | şiddet: {k['siddet']} (oran {k['oran']:.1%})"
                   + (f" | tip: {k['alt_tip']}" if k["alt_tip"] not in ("yok",) else ""))
        out.append(f"   İşlem: {k['islem_ad']}" + (f"  (alternatif: {', '.join(k['alternatifler'])})" if k["alternatifler"] else ""))
        for ad, key in (("Parça", "parca_bedeli"), ("İşçilik", "iscilik"), ("Boya", "boya")):
            if k[key]:
                out.append(f"   {ad:8s}: {tl(k[key])}")
        out.append(f"   TOPLAM  : {tl(k['toplam'])}  | belirsizlikle: {tl(k['toplam_genis'])}  [fiyat: {k['fiyat_guveni']}]")
        for n in k["notlar"]:
            out.append(f"   ⚠ {n}")
    out += ["\n" + "=" * 64, f"TOPLAM (KDV dahil): {tl(rapor['toplam_kdv_dahil'])}",
            f"Belirsizlik dahil : {tl(rapor['toplam_genis_kdv_dahil'])}", "=" * 64]
    out += [f"🚩 {b}" for b in rapor["bayraklar"]]
    out += [f"• {u}" for u in rapor["uyarilar"]]
    return "\n".join(out)


if __name__ == "__main__":
    eng = CostEngine()
    rapor = eng.assess(
        {"model": "Fiat Egea", "yil": 2022, "far_tipi": "halojen", "boya": "metalik"},
        [
            {"parca": "on_tampon", "tespitler": [{"sinif": "surface_damage", "guven": 0.8, "oran": 0.07, "uzama": 6.0, "doluluk": 0.3}]},
            {"parca": "on_far", "taraf": "sol", "tespitler": [{"sinif": "broken_light", "guven": 0.9, "oran": 0.3}]},
        ],
    )
    print(format_report(rapor))
