"""
Servis Güven Skoru — referans uygulama (Dart'ta aynı formüller)
===============================================================
Fikir: AI ön değerlendirmesi her kalem için bir maliyet ARALIĞI [L, H] üretir.
Anlaşmalı servisin teklif ettiği tutar E bu aralıkla karşılaştırılır. Tek dosyada
"servis yanlış" denmez; skor çok dosya üzerinden birikir (EMA) ve servisler
arasında z-skoru ile kıyaslanır.

1) Kalem sapması (AI'ın fiyat aralığı; aralık içindeyse 0):
       E > H : d = ln(E/H) / T        E < L : d = ln(L/E) / T
       T = ln(1.25)  → aralığın %25 dışına çıkan tutar o kalemde tam sapma (d = 1)
   yön = +1 (şişirme), -1 (küçümseme), 0 (aralık içinde)
2) Ağırlık: w = model güvenilirliği (sınıf güvenilirliği × tespit güveni).
   AI'ın emin olmadığı kalemler skoru az etkiler.
3) Dosya skoru: 100 × (1 − Σ w·min(d,1) / Σ w)
4) Genel skor: EMA, α = 0.1 (son dosyalar daha ağırlıklı); 10 dosyadan azsa
   "yetersiz veri".
5) Havuz kıyası: servisin ortalama dosya skorunun, tüm servislerin ortalama
   skorlarına göre z-skoru (σ verilerden hesaplanır).

SINIR: Formül gerçek servis faturalarıyla kalibre edilmemiştir; sistem bir karar
destek / inceleme önceliklendirme aracıdır, ceza aracı değildir. (Alan adı "eksper_tl"
Dart ile uyum için korunmuştur; v2de değer servisin teklif tutarıdır.)
"""
from __future__ import annotations

import math
from typing import Dict, List, Optional

TOLERANS = math.log(1.25)
EMA_ALPHA = 0.1
MIN_DOSYA = 10


def kalem_sapmasi(eksper_tl: float, alt: float, ust: float) -> Dict[str, float]:
    alt, ust = max(alt, 1.0), max(ust, 1.0)
    if ust < alt:
        alt, ust = ust, alt
    e = max(eksper_tl, 1.0)
    w = TOLERANS
    if e > ust:
        return {"d": math.log(e / ust) / w, "yon": 1}
    if e < alt:
        return {"d": math.log(alt / e) / w, "yon": -1}
    return {"d": 0.0, "yon": 0}


def dosya_skoru(kalemler: List[dict]) -> dict:
    """kalemler: [{'eksper_tl', 'alt', 'ust', 'agirlik'}] → skor ve bayraklar"""
    top_w, top_wd = 0.0, 0.0
    detay = []
    for k in kalemler:
        s = kalem_sapmasi(k["eksper_tl"], k["alt"], k["ust"])
        w = max(k.get("agirlik", 1.0), 0.0)
        dc = min(s["d"], 1.0)
        top_w += w
        top_wd += w * dc
        bayrak = "yesil" if s["d"] == 0 else ("sari" if s["d"] < 0.5 else "kirmizi")
        detay.append({**s, "agirlik": w, "bayrak": bayrak})
    skor = 100.0 if top_w == 0 else 100.0 * (1.0 - top_wd / top_w)
    yonler = [d["yon"] for d in detay if d["yon"] != 0]
    return {"skor": round(skor, 2), "kalemler": detay,
            "egilim": (sum(yonler) / len(yonler)) if yonler else 0.0}


def genel_skor(dosya_skorlari: List[float], alpha: float = EMA_ALPHA) -> dict:
    """Kronolojik dosya skorları → EMA. İlk değer ilk dosya skorudur."""
    if not dosya_skorlari:
        return {"skor": None, "dosya_sayisi": 0, "yeterli": False}
    ema = dosya_skorlari[0]
    for s in dosya_skorlari[1:]:
        ema = alpha * s + (1 - alpha) * ema
    return {"skor": round(ema, 2), "dosya_sayisi": len(dosya_skorlari),
            "yeterli": len(dosya_skorlari) >= MIN_DOSYA}


def havuz_z(ortalamalar: Dict[str, float]) -> Dict[str, Optional[float]]:
    """Eksper → ortalama dosya skoru. Döner eksper → z (düşük z = havuza göre kötü)."""
    vals = list(ortalamalar.values())
    if len(vals) < 2:
        return {k: None for k in ortalamalar}
    mu = sum(vals) / len(vals)
    sd = math.sqrt(sum((x - mu) ** 2 for x in vals) / (len(vals) - 1))
    if sd == 0:
        return {k: 0.0 for k in ortalamalar}
    return {k: round((x - mu) / sd, 3) for k, x in ortalamalar.items()}
