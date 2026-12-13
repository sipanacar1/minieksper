import json
import math
import os
import sys

import pytest

sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))
from engine import CostEngine, load_db, mask_features  # noqa: E402
from trust import dosya_skoru, genel_skor, kalem_sapmasi, havuz_z  # noqa: E402

ENG = CostEngine()
DB = load_db()


def one(arac, parca, tespitler, taraf=None):
    r = ENG.assess(arac, [{"parca": parca, "taraf": taraf, "tespitler": tespitler}])
    return r, r["kalemler"][0]


# --- veri bütünlüğü ---
def test_her_fiyat_satirinin_kaynagi_ve_url_si_var():
    for e in DB["parca_fiyatlari"]:
        assert e["kaynak"] and e["url"], e
        assert e["min"] <= e["max"], e
        assert e["model"] in DB["araclar"], e
        assert e["parca"] in DB["parcalar"], e


def test_eski_v2_hatalari_duzeltildi():
    # Regresyon: 208 far fiyatı tampon fiyatıyla karışmamalı
    far208 = [e for e in DB["parca_fiyatlari"] if e["model"] == "Peugeot 208" and e["parca"] == "on_far"]
    assert far208 and all(e["max"] < 10000 for e in far208)
    # Egea farında halojen/LED ayrımı
    egea = {e.get("varyant") for e in DB["parca_fiyatlari"] if e["model"] == "Fiat Egea" and e["parca"] == "on_far"}
    assert {"halojen", "led"} <= egea


# --- kurallar ---
def test_egea_halojen_far_degisimi_kaynak_fiyatini_kullanir():
    _, k = one({"model": "Fiat Egea", "far_tipi": "halojen"}, "on_far", [{"sinif": "broken_light", "guven": 0.9, "oran": 0.3}], "sol")
    assert k["islem"] == "degisim"
    assert k["parca_bedeli"] == [3350, 5200]
    assert k["fiyat_guveni"] == "aralik"


def test_led_far_halojenden_pahali():
    _, h = one({"model": "Fiat Egea", "far_tipi": "halojen"}, "on_far", [{"sinif": "broken_light", "guven": 0.9, "oran": 0.3}])
    _, l = one({"model": "Fiat Egea", "far_tipi": "led"}, "on_far", [{"sinif": "broken_light", "guven": 0.9, "oran": 0.3}])
    assert l["toplam"][0] > h["toplam"][1]


def test_kdv_haric_kaynak_kdvli_hesaplanir():
    _, k = one({"model": "Renault Clio", "parca_tercihi": "orijinal"}, "stop_lambasi", [{"sinif": "broken_light", "guven": 0.9, "oran": 0.5}])
    assert k["parca_bedeli"] == [9250, 9250]  # 7.708,33 + %20


def test_cizik_hafif_rotus_gocuk_hafif_pdr():
    _, c = one({"model": "Fiat Egea"}, "on_kapi", [{"sinif": "surface_damage", "guven": 0.8, "oran": 0.02, "uzama": 8, "doluluk": 0.2}])
    _, g = one({"model": "Fiat Egea"}, "on_kapi", [{"sinif": "surface_damage", "guven": 0.8, "oran": 0.02, "uzama": 1.3, "doluluk": 0.8}])
    assert c["islem"] == "rotus" and g["islem"] == "pdr_kucuk"


def test_lokal_boya_panel_boyadan_pahali_olamaz():
    _, k = one({"model": "Fiat Egea", "boya": "metalik"}, "on_tampon", [{"sinif": "surface_damage", "guven": 0.8, "oran": 0.1, "alt_tip": "cizik"}])
    assert k["islem"] == "lokal_boya"
    panel = DB["iscilik"]["panel_boya"]["tampon"]["metalik"]
    assert k["boya"][1] <= panel * 1.2


def test_ayni_parcadaki_hasarlar_tek_kalem_ve_degisim_kapsar():
    r, k = one({"model": "Fiat Egea"}, "on_tampon", [
        {"sinif": "surface_damage", "guven": 0.8, "oran": 0.03, "alt_tip": "cizik"},
        {"sinif": "surface_damage", "guven": 0.8, "oran": 0.03, "alt_tip": "cizik"},
        {"sinif": "lost_parts", "guven": 0.7, "oran": 0.1, "kapsam": "panel"},
    ])
    assert len(r["kalemler"]) == 1
    assert k["islem"] == "degisim" and k["belirleyici_sinif"] == "lost_parts"


def test_yuzey_oranlari_toplanir():
    _, k = one({"model": "Fiat Egea"}, "on_kapi", [
        {"sinif": "surface_damage", "guven": 0.8, "oran": 0.04, "alt_tip": "cizik"},
        {"sinif": "surface_damage", "guven": 0.8, "oran": 0.04, "alt_tip": "cizik"},
    ])
    assert k["siddet"] == "orta"


def test_uyumsuz_sinif_maliyete_katilmaz():
    _, k = one({"model": "Fiat Egea"}, "on_kapi", [{"sinif": "broken_light", "guven": 0.9, "oran": 0.1}])
    assert k["islem"] is None and k["toplam"] == [0, 0]


def test_belirsizlik_dusuk_guvende_genisler():
    _, a = one({"model": "Fiat Egea"}, "on_cam", [{"sinif": "broken_glass", "guven": 0.95, "oran": 0.3}])
    _, b = one({"model": "Fiat Egea"}, "on_kapi", [{"sinif": "surface_damage", "guven": 0.4, "oran": 0.1, "alt_tip": "cizik"}])
    oran_a = a["toplam_genis"][1] / a["toplam"][1]
    oran_b = b["toplam_genis"][1] / b["toplam"][1]
    assert oran_b > oran_a


def test_mevzuat_bayraklari():
    r = ENG.assess({"model": "Volkswagen Golf", "parca_tercihi": "orijinal", "rayic": 60000}, [
        {"parca": "on_tampon", "tespitler": [{"sinif": "lost_parts", "guven": 0.9, "oran": 0.3, "kapsam": "panel"}]},
        {"parca": "kaput", "tespitler": [{"sinif": "punctured", "guven": 0.9, "oran": 0.3}]},
    ])
    assert any("40.000" in b for b in r["bayraklar"])
    assert any("rayiç" in b for b in r["bayraklar"])


def test_bilinmeyen_model_yedek_tablo_tahmin():
    _, k = one({"model": "BMW 320i", "fiyat_grubu": "ithal_premium"}, "on_kapi", [{"sinif": "lost_parts", "guven": 0.9, "oran": 0.3, "kapsam": "panel"}])
    assert k["fiyat_guveni"] == "tahmin" and "TAHMİN" in k["fiyat_kaynagi"][0]


def test_mask_features_cizik_ve_gocuk():
    import numpy as np
    m = np.zeros((100, 100), bool)
    m[48:51, 5:95] = True
    f = mask_features(m)
    assert f["uzama"] > 4
    m2 = np.zeros((100, 100), bool)
    yy, xx = np.ogrid[:100, :100]
    m2[(yy - 50) ** 2 + (xx - 50) ** 2 < 400] = True
    f2 = mask_features(m2)
    assert f2["uzama"] < 1.5 and f2["doluluk"] > 0.6
    assert ENG.surface_subtype(f["uzama"], f["doluluk"]) == "cizik"
    assert ENG.surface_subtype(f2["uzama"], f2["doluluk"]) == "gocuk"


# --- güven skoru ---
def test_kalem_sapmasi():
    assert kalem_sapmasi(5000, 4000, 6000)["d"] == 0
    s = kalem_sapmasi(9000, 4000, 6000)
    assert s["yon"] == 1 and s["d"] == pytest.approx(math.log(1.5) / math.log(1.25), abs=1e-9)
    assert kalem_sapmasi(2000, 4000, 6000)["yon"] == -1


def test_dosya_ve_genel_skor():
    iyi = dosya_skoru([{"eksper_tl": 5000, "alt": 4000, "ust": 6000, "agirlik": 0.8}])
    kotu = dosya_skoru([{"eksper_tl": 12000, "alt": 4000, "ust": 6000, "agirlik": 0.8}])
    assert iyi["skor"] == 100 and kotu["skor"] == 0
    g = genel_skor([90] * 5)
    assert g["skor"] == 90 and not g["yeterli"]
    z = havuz_z({"a": 90, "b": 88, "c": 40})
    assert z["c"] < 0 < z["a"]


# --- Dart eşitliği için vektörler güncel mi ---
def test_vektorler_guncel():
    path = os.path.join(os.path.dirname(__file__), "test_vectors.json")
    if not os.path.exists(path):
        pytest.skip("make_vectors.py çalıştırılmadı")
    with open(path, encoding="utf-8") as f:
        v = json.load(f)
    for s in v["maliyet"]:
        assert json.loads(json.dumps(ENG.assess(s["arac"], s["kalemler"]))) == s["beklenen"], s["ad"]


# --- v2: şiddet düzeltme ve eksik parça kapsamı ---
def test_eksper_siddet_duzeltmesi_kullanilir():
    t = [{"sinif": "surface_damage", "guven": 0.8, "oran": 0.02, "alt_tip": "gocuk"}]
    _, a = one({"model": "Fiat Egea"}, "on_kapi", t)
    r = ENG.assess({"model": "Fiat Egea"}, [{"parca": "on_kapi", "tespitler": t, "siddet_override": "agir"}])
    b = r["kalemler"][0]
    assert a["siddet"] == "hafif" and a["siddet_kaynagi"] == "model"
    assert b["siddet"] == "agir" and b["siddet_kaynagi"] == "eksper"
    assert b["toplam"][0] > a["toplam"][0]


def test_eksik_parca_varsayilan_alt_parca():
    _, k = one({"model": "Fiat Egea"}, "on_tampon", [{"sinif": "lost_parts", "guven": 0.8, "oran": 0.05}])
    assert k["islem"] == "alt_parca_degisim"
    assert k["parca_bedeli"] == [900, 1620] and k["iscilik"] == [550, 1100]  # 0,5–1 saat × 1.100 TL


def test_eksik_parca_panel_secilirse_tum_parca_degisir():
    _, k = one({"model": "Fiat Egea"}, "on_tampon", [{"sinif": "lost_parts", "guven": 0.8, "oran": 0.05, "kapsam": "panel"}])
    assert k["islem"] == "degisim"


def test_alt_parca_boya_islemine_eklenir():
    t = [{"sinif": "surface_damage", "guven": 0.8, "oran": 0.03, "alt_tip": "cizik"}]
    _, a = one({"model": "Fiat Egea"}, "on_tampon", t)
    _, b = one({"model": "Fiat Egea"}, "on_tampon", t + [{"sinif": "lost_parts", "guven": 0.8, "oran": 0.02}])
    assert b["islem"] == a["islem"] == "rotus"
    assert b["toplam"][0] == a["toplam"][0] + 900 + 550
