"""Wspólna część skryptów pobierających dane: certyfikaty, ponawianie zapytań, zapis plików."""

from __future__ import annotations

import io
import sys
import time
from collections.abc import Callable
from pathlib import Path

# Używaj magazynu certyfikatów Windows (np. gdy antywirus skanuje ruch HTTPS).
# Bez tego requests nie ufa certyfikatom podstawianym przez Avast/ESET/proxy firmowe.
try:
    import truststore

    truststore.inject_into_ssl()
except ImportError:
    pass

import pandas as pd
import requests

# Gdy wydruk idzie do pliku, Windows koduje go w cp1250 i znak „→” przerywałby skrypt.
for strumien in (sys.stdout, sys.stderr):
    if isinstance(strumien, io.TextIOWrapper):
        strumien.reconfigure(errors="replace")

KATALOG_PROJEKTU = Path(__file__).resolve().parent.parent
STATUSY_CHWILOWE = {429, 500, 502, 503, 504}


def pobierz(
    sesja: requests.Session, url: str, *, timeout: int, parametry: dict | None = None, prob: int = 4, odstep: float = 5
) -> requests.Response:
    """GET ponawiany z rosnącym odstępem po błędzie sieci lub serwera (także po zerwaniu w połowie pliku)."""
    proba = 1
    while True:
        try:
            odpowiedz = sesja.get(url, params=parametry, timeout=timeout)
            if odpowiedz.status_code not in STATUSY_CHWILOWE or proba == prob:
                odpowiedz.raise_for_status()
                return odpowiedz
            powod = f"HTTP {odpowiedz.status_code}"
        except (requests.ConnectionError, requests.Timeout, requests.exceptions.ChunkedEncodingError) as blad:
            if proba == prob:
                raise
            powod = type(blad).__name__
        print(f" (ponawiam: {powod})", end="", flush=True)
        time.sleep(odstep * proba)
        proba += 1


def zapisz_atomowo(sciezka: Path, zapis: Callable[[Path], object]) -> None:
    """Zapis do pliku tymczasowego i podmiana, więc przerwanie nie zostawia uciętego pliku."""
    sciezka.parent.mkdir(parents=True, exist_ok=True)
    tymczasowy = sciezka.with_name(sciezka.name + ".part")
    zapis(tymczasowy)
    try:
        tymczasowy.replace(sciezka)
    except PermissionError:
        tymczasowy.unlink()
        raise SystemExit(f"Nie można zapisać {sciezka} – zamknij ten plik, jeśli jest otwarty (np. w Excelu).") from None


def zapisz_wynik(df: pd.DataFrame, sciezka: Path, *, kompletny: bool, index: bool = True) -> Path:
    """Zapisuje CSV i zwraca jego ścieżkę. Niepełny wynik trafia obok, do *.niepelny.csv,
    żeby nie zastąpić kompletnego pliku, z którego korzystają wykresy."""
    if not kompletny:
        sciezka = sciezka.with_name(f"{sciezka.stem}.niepelny{sciezka.suffix}")
    zapisz_atomowo(sciezka, lambda plik: df.to_csv(plik, index=index, encoding="utf-8", date_format="%Y-%m-%d"))
    return sciezka
