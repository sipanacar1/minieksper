"""Python referans motorundan Dart eşitlik testleri için test vektörleri üretir.
Çalıştır: python make_vectors.py  → tests/test_vectors.json
"""
import json
import os

from engine import CostEngine
from trust import dosya_skoru, genel_skor, kalem_sapmasi

HERE = os.path.dirname(__file__)

SENARYOLAR = [
    ("egea_tampon_cizik_far", {"model": "Fiat Egea", "yil": 2022, "far_tipi": "halojen", "boya": "metalik"}, [
        {"parca": "on_tampon", "tespitler": [{"sinif": "surface_damage", "guven": 0.8, "oran": 0.07, "uzama": 6.0, "doluluk": 0.3}]},
        {"parca": "on_far", "taraf": "sol", "tespitler": [{"sinif": "broken_light", "guven": 0.9, "oran": 0.3}]},
    ]),
    ("golf_agir_on_yetkili_orijinal", {"model": "Volkswagen Golf", "yil": 2023, "boya": "metalik", "parca_tercihi": "orijinal", "servis": "yetkili"}, [
        {"parca": "kaput", "tespitler": [{"sinif": "surface_damage", "guven": 0.7, "oran": 0.28, "uzama": 1.5, "doluluk": 0.7}]},
        {"parca": "on_far", "taraf": "sag", "tespitler": [{"sinif": "broken_light", "guven": 0.85, "oran": 0.4}]},
        {"parca": "on_tampon", "tespitler": [{"sinif": "lost_parts", "guven": 0.6, "oran": 0.12}, {"sinif": "surface_damage", "guven": 0.5, "oran": 0.05}]},
    ]),
    ("tucson_cam_camurluk", {"model": "Hyundai Tucson", "yil": 2024, "boya": "duz", "servis": "ozel"}, [
        {"parca": "on_cam", "tespitler": [{"sinif": "broken_glass", "guven": 0.93, "oran": 0.3}]},
        {"parca": "on_camurluk", "taraf": "sag", "tespitler": [{"sinif": "surface_damage", "guven": 0.65, "oran": 0.03, "uzama": 2.0, "doluluk": 0.6}]},
    ]),
    ("bilinmeyen_model_premium_kapi", {"model": "BMW 320i", "fiyat_grubu": "ithal_premium", "yil": 2018, "boya": "sedefli"}, [
        {"parca": "on_kapi", "taraf": "sol", "tespitler": [{"sinif": "punctured", "guven": 0.7, "oran": 0.04}]},
        {"parca": "arka_kapi", "taraf": "sol", "tespitler": [{"sinif": "surface_damage", "guven": 0.6, "oran": 0.15, "alt_tip": "cizik"}]},
    ]),
    ("clio_stop_kdv_haric_kaynak", {"model": "Renault Clio", "yil": 2021, "parca_tercihi": "orijinal", "rayic": 30000}, [
        {"parca": "stop_lambasi", "taraf": "sol", "tespitler": [{"sinif": "broken_light", "guven": 0.8, "oran": 0.5}]},
        {"parca": "arka_tampon", "tespitler": [{"sinif": "punctured", "guven": 0.6, "oran": 0.25}]},
        {"parca": "yan_cam", "taraf": "sol", "tespitler": []},
    ]),
    ("uyumsuz_sinif_ve_belirsiz_tip", {"model": "Hyundai i20", "yil": 2015}, [
        {"parca": "on_camurluk", "taraf": "sol", "tespitler": [{"sinif": "broken_light", "guven": 0.5, "oran": 0.02}, {"sinif": "surface_damage", "guven": 0.4, "oran": 0.02}]},
        {"parca": "arka_tampon", "tespitler": [{"sinif": "surface_damage", "guven": 0.9, "oran": 0.5}]},
    ]),
    # v2: eksper şiddet düzeltmesi + eksik parça kapsamı (alt parça / panel)
    ("v2_siddet_duzeltme_alt_parca", {"model": "Fiat Egea", "yil": 2020, "parca_tercihi": "orijinal", "servis": "yetkili"}, [
        {"parca": "on_kapi", "taraf": "sol", "siddet_override": "agir",
         "tespitler": [{"sinif": "surface_damage", "guven": 0.7, "oran": 0.02, "uzama": 1.3, "doluluk": 0.8}]},
        {"parca": "on_tampon", "tespitler": [{"sinif": "lost_parts", "guven": 0.8, "oran": 0.04},
                                            {"sinif": "surface_damage", "guven": 0.6, "oran": 0.03, "alt_tip": "cizik"}]},
        {"parca": "arka_tampon", "tespitler": [{"sinif": "lost_parts", "guven": 0.7, "oran": 0.2, "kapsam": "panel"}]},
    ]),
]

GUVEN_VAKALARI = [
    {"eksper_tl": 5000, "alt": 4000, "ust": 6000},
    {"eksper_tl": 9000, "alt": 4000, "ust": 6000},
    {"eksper_tl": 2000, "alt": 4000, "ust": 6000},
    {"eksper_tl": 7200, "alt": 4500, "ust": 5200},
    {"eksper_tl": 12000, "alt": 3000, "ust": 18000},
    {"eksper_tl": 100, "alt": 3000, "ust": 3000},
]


def main():
    eng = CostEngine()
    vectors = {"maliyet": [], "kalem_sapmasi": [], "dosya_skoru": None, "genel_skor": None}
    for ad, arac, kalemler in SENARYOLAR:
        vectors["maliyet"].append({"ad": ad, "arac": arac, "kalemler": kalemler,
                                   "beklenen": eng.assess(arac, kalemler)})
    for v in GUVEN_VAKALARI:
        vectors["kalem_sapmasi"].append({**v, "beklenen": kalem_sapmasi(**v)})
    dk = [{**v, "agirlik": w} for v, w in zip(GUVEN_VAKALARI, [0.8, 0.8, 0.3, 0.6, 0.2, 0.5])]
    vectors["dosya_skoru"] = {"girdi": dk, "beklenen": dosya_skoru(dk)}
    gs = [95, 90, 40, 88, 92, 91, 30, 85, 87, 90, 89]
    vectors["genel_skor"] = {"girdi": gs, "beklenen": genel_skor(gs)}
    os.makedirs(os.path.join(HERE, "tests"), exist_ok=True)
    with open(os.path.join(HERE, "tests", "test_vectors.json"), "w", encoding="utf-8") as f:
        json.dump(vectors, f, ensure_ascii=False, indent=1)
    print(f"{len(vectors['maliyet'])} maliyet senaryosu yazıldı.")


if __name__ == "__main__":
    main()
