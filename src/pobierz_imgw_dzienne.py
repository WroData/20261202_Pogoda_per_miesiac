"""
Pobiera dane dobowe IMGW-PIB dla stacji Wrocław-Strachowice (kod 351160424)
z archiwum danepubliczne.imgw.pl i zapisuje je jako jeden szereg w pliku CSV.

Źródła w archiwum IMGW (katalog dane_meteorologiczne/dobowe):
    1951–1965  klimat/  – pliki roczne ze wszystkimi stacjami klimatologicznymi
    od 1966    synop/   – pliki stacji synoptycznej (5-letnie do 2000 r., potem roczne;
                          rok bieżący w plikach miesięcznych ze wszystkimi stacjami)
Wrocław-Strachowice ma ten sam kod 351160424 w obu zbiorach.

Kolumny wyniku:
    tmax              – maksymalna temperatura dobowa [°C]
    tmin              – minimalna temperatura dobowa [°C]
    tsr               – średnia temperatura dobowa [°C]
    tmin_grunt        – minimalna temperatura przy gruncie [°C]
    opad              – dobowa suma opadu [mm]
    rodzaj_opadu      – S (śnieg) / W (woda)
    snieg             – wysokość pokrywy śnieżnej [cm]
    uslonecznienie    – usłonecznienie [h]               (tylko synop, od 1966)
    zachmurzenie      – średnie zachmurzenie ogólne [oktanty]
    wiatr             – średnia prędkość wiatru [m/s]
    wilgotnosc        – średnia wilgotność względna [%]
    cisnienie         – średnie ciśnienie na poziomie morza [hPa]   (tylko synop)
    cisnienie_stacja  – średnie ciśnienie na poziomie stacji [hPa]  (tylko synop)

Statusy IMGW: "8" = brak pomiaru (→ pusta wartość), "9" = brak zjawiska (→ 0,
np. brak opadu albo brak pokrywy śnieżnej).

Uwaga: IMGW opublikował dobowe agregaty z obserwacji terminowych (zachmurzenie, wiatr,
wilgotność, ciśnienie) tylko do czerwca 2024 r. – później te kolumny są puste.
Pozostałe kolumny są aktualizowane ok. 5. dnia roboczego po zakończeniu miesiąca.

Przykłady:
    py src/pobierz_imgw_dzienne.py
    py src/pobierz_imgw_dzienne.py --od 1991-01-01 --do 2020-12-31 --wyjscie data/imgw_1991_2020.csv
    py src/pobierz_imgw_dzienne.py --odswiez

Z domyślnego pliku korzystają wykresy, dlatego dla krótszego zakresu podaj własne --wyjscie.
Gdy któregoś pliku nie uda się pobrać, wynik trafia do *.niepelny.csv, a skrypt zwraca kod 2.

Źródło danych: Instytut Meteorologii i Gospodarki Wodnej – Państwowy Instytut Badawczy.
"""

from __future__ import annotations

import argparse
import io
import re
import sys
import zipfile
from datetime import date
from pathlib import Path
from urllib.parse import unquote

import numpy as np
import pandas as pd
import requests

from wspolne import KATALOG_PROJEKTU, pobierz, zapisz_atomowo, zapisz_wynik

URL_DOBOWE = "https://danepubliczne.imgw.pl/data/dane_pomiarowo_obserwacyjne/dane_meteorologiczne/dobowe/"
KOD_STACJI = "351160424"  # Wrocław-Strachowice
KOD_SYNOP = "424"  # skrócony kod używany w nazwach plików synop
NAJWCZESNIEJSZA_DATA = date(1951, 1, 1)

WYJSCIE_DOMYSLNE = KATALOG_PROJEKTU / "data" / "wroclaw_imgw_dzienne.csv"
CACHE_DOMYSLNY = KATALOG_PROJEKTU / "data" / "imgw_zip"

# Kolumny plików wg opisów s_d_format.txt, s_d_t_format.txt, k_d_format.txt, k_d_t_format.txt.
_META = ["NSP", "POST", "ROK", "MC", "DZ"]


def _z_statusem(*kody: str) -> list[str]:
    """Po każdej kolumnie pomiaru IMGW daje kolumnę jej statusu, z przedrostkiem W."""
    return [k for kod in kody for k in (kod, f"W{kod}")]


KOLUMNY_S_D = _META + _z_statusem("TMAX", "TMIN", "STD", "TMNG", "SMDB") + ["ROOP"] + _z_statusem(
    "PKSN", "RWSN", "USL", "DESZ", "SNEG", "DISN", "GRAD", "MGLA", "ZMGL", "SADZ", "GOLO",
    "ZMNI", "ZMWS", "ZMET", "FF10", "FF15", "BRZA", "ROSA", "SZRO", "DZPS", "DZBL",
) + ["SGR"] + _z_statusem("IZD", "IZG", "AKTN")
KOLUMNY_S_D_T = _META + _z_statusem("NOS", "FWS", "TEMP", "CPW", "WLGS", "PPPS", "PPPM", "WODZ", "WONO")
KOLUMNY_K_D = _META + _z_statusem("TMAX", "TMIN", "STD", "TMNG", "SMDB") + ["ROOP"] + _z_statusem("PKSN")
KOLUMNY_K_D_T = _META + _z_statusem("TEMP", "WLGS", "FWS", "NOS")

# Prefiks nazwy pliku w ZIP → układ kolumn. Dłuższe prefiksy muszą być pierwsze.
UKLADY = [
    ("s_d_t_", KOLUMNY_S_D_T),
    ("k_d_t_", KOLUMNY_K_D_T),
    ("s_d_", KOLUMNY_S_D),
    ("k_d_", KOLUMNY_K_D),
]

# Kod IMGW → nazwa kolumny w wyniku (kolejność = kolejność kolumn w CSV).
MAPA_KOLUMN = {
    "TMAX": "tmax",
    "TMIN": "tmin",
    "STD": "tsr",
    "TMNG": "tmin_grunt",
    "SMDB": "opad",
    "ROOP": "rodzaj_opadu",
    "PKSN": "snieg",
    "USL": "uslonecznienie",
    "NOS": "zachmurzenie",
    "FWS": "wiatr",
    "WLGS": "wilgotnosc",
    "PPPM": "cisnienie",
    "PPPS": "cisnienie_stacja",
}
KOLUMNY_TEKSTOWE = {"ROOP"}


def parsuj_argumenty() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Pobiera dane dobowe IMGW dla Wrocławia-Strachowic i zapisuje do CSV.",
    )
    parser.add_argument(
        "--od",
        type=date.fromisoformat,
        default=NAJWCZESNIEJSZA_DATA,
        help=f"data początkowa RRRR-MM-DD (domyślnie {NAJWCZESNIEJSZA_DATA})",
    )
    parser.add_argument(
        "--do",
        type=date.fromisoformat,
        default=date.today(),
        help="data końcowa RRRR-MM-DD, włącznie (domyślnie dzisiaj)",
    )
    parser.add_argument(
        "--wyjscie",
        type=Path,
        default=WYJSCIE_DOMYSLNE,
        help=f"ścieżka pliku CSV (domyślnie {WYJSCIE_DOMYSLNE.relative_to(KATALOG_PROJEKTU)})",
    )
    parser.add_argument(
        "--cache",
        type=Path,
        default=CACHE_DOMYSLNY,
        help=f"katalog na pobrane pliki ZIP (domyślnie {CACHE_DOMYSLNY.relative_to(KATALOG_PROJEKTU)})",
    )
    parser.add_argument(
        "--odswiez",
        action="store_true",
        help="pobierz ponownie wszystkie pliki, także te już zapisane w cache",
    )
    args = parser.parse_args()
    if args.do < args.od:
        parser.error("--do nie może być wcześniejsze niż --od")
    return args


# ---------------------------------------------------------------------------
# Wybór i pobieranie plików
# ---------------------------------------------------------------------------


def lista_katalogu(sesja: requests.Session, sciezka: str) -> list[str]:
    """Nazwy plików i podkatalogów z listingu katalogu serwera IMGW (ścieżka względem dobowe/)."""
    strona = pobierz(sesja, URL_DOBOWE + sciezka, timeout=60).text
    return [unquote(h) for h in re.findall(r'href="([^"?/][^"]*)"', strona)]


def zakres_katalogu(nazwa: str) -> tuple[int, int] | None:
    """'1966_1970/' → (1966, 1970), '2001/' → (2001, 2001), inne → None."""
    if m := re.fullmatch(r"(\d{4})(?:_(\d{4}))?/", nazwa):
        return int(m[1]), int(m[2] or m[1])
    return None


def katalogi_lat(sesja: requests.Session, zbior: str) -> dict[str, tuple[int, int]]:
    """Podkatalogi zbioru („synop/” lub „klimat/”) z zakresami lat, chronologicznie."""
    katalogi = {nazwa: zakres for nazwa in lista_katalogu(sesja, zbior) if (zakres := zakres_katalogu(nazwa))}
    if not katalogi:
        raise ValueError(f"nie rozpoznano listy katalogów {zbior} – IMGW mógł zmienić stronę")
    return dict(sorted(katalogi.items()))


def pliki_klimat(sesja: requests.Session, rok_od: int, rok_do: int) -> list[str]:
    """Pliki klimatologiczne: wszystkie stacje, jeden rok."""
    pliki: list[str] = []
    for katalog, (od, do) in katalogi_lat(sesja, "klimat/").items():
        lata = range(max(od, rok_od), min(do, rok_do) + 1)
        if lata:
            zawartosc = set(lista_katalogu(sesja, f"klimat/{katalog}"))
            pliki += [f"klimat/{katalog}{rok}_k.zip" for rok in lata if f"{rok}_k.zip" in zawartosc]
    return pliki


def pliki_do_pobrania(sesja: requests.Session, rok_od: int, rok_do: int) -> list[str]:
    """Ścieżki (względem katalogu dobowe/) plików ZIP potrzebnych dla lat rok_od..rok_do."""
    synop = katalogi_lat(sesja, "synop/")
    pierwszy_rok_synop = min(od for od, _ in synop.values())
    # Lata sprzed danych synoptycznych są w plikach klimatologicznych.
    pliki = pliki_klimat(sesja, rok_od, min(rok_do, pierwszy_rok_synop - 1)) if rok_od < pierwszy_rok_synop else []

    for katalog, (od, do) in synop.items():
        if do < rok_od or od > rok_do:
            continue
        if od != do:
            # Katalog 5-letni: jeden plik stacji na cały okres.
            pliki.append(f"synop/{katalog}{od}_{do}_{KOD_SYNOP}_s.zip")
            continue
        zawartosc = lista_katalogu(sesja, f"synop/{katalog}")
        plik_stacji = f"{od}_{KOD_SYNOP}_s.zip"
        if plik_stacji in zawartosc:
            pliki.append(f"synop/{katalog}{plik_stacji}")
        else:
            # Rok bieżący: pliki miesięczne ze wszystkimi stacjami.
            pliki += sorted(f"synop/{katalog}{p}" for p in zawartosc if re.fullmatch(rf"{od}_\d\d_s\.zip", p))

    return pliki


def plik_z_cache(sesja: requests.Session, sciezka: str, cache: Path, odswiez: bool) -> Path:
    """Zwraca lokalną kopię pliku; pliki z ostatnich dwóch lat pobiera zawsze (IMGW je poprawia)."""
    lokalny = cache / sciezka
    swiezy = int(lokalny.name[:4]) >= date.today().year - 1
    if lokalny.exists() and not odswiez and not swiezy:
        return lokalny

    zawartosc = pobierz(sesja, URL_DOBOWE + sciezka, timeout=120).content
    if not zipfile.is_zipfile(io.BytesIO(zawartosc)):
        raise zipfile.BadZipFile("serwer nie zwrócił archiwum ZIP")  # taki plik nie może trafić do cache
    zapisz_atomowo(lokalny, lambda plik: plik.write_bytes(zawartosc))
    return lokalny


# ---------------------------------------------------------------------------
# Wczytywanie i ujednolicanie danych
# ---------------------------------------------------------------------------


def uklad_kolumn(nazwa_pliku: str) -> list[str] | None:
    """Kolumny pliku CSV według prefiksu nazwy; None dla plików, których skrypt nie używa."""
    nazwa = Path(nazwa_pliku).name.lower()
    for prefiks, kolumny in UKLADY:
        if nazwa.startswith(prefiks):
            return kolumny
    return None


def przelicz(surowe: pd.DataFrame) -> pd.DataFrame:
    """Surowe wiersze IMGW (tekst) → wartości liczbowe z uwzględnieniem statusów 8/9."""
    indeks = pd.to_datetime(
        pd.DataFrame({"year": surowe["ROK"], "month": surowe["MC"], "day": surowe["DZ"]}).astype(int)
    )
    wynik = pd.DataFrame(index=pd.DatetimeIndex(indeks, name="data"))

    for kod, nazwa in MAPA_KOLUMN.items():
        if kod not in surowe.columns:
            continue
        tekst = surowe[kod].str.strip().to_numpy()
        if kod in KOLUMNY_TEKSTOWE:
            wynik[nazwa] = np.where(tekst == "", None, tekst)
            continue
        wartosc = pd.to_numeric(pd.Series(tekst), errors="coerce").to_numpy(dtype=float)
        status = surowe[f"W{kod}"].str.strip().to_numpy()
        wartosc = np.where(status == "9", 0.0, wartosc)  # brak zjawiska
        wartosc = np.where(status == "8", np.nan, wartosc)  # brak pomiaru
        wynik[nazwa] = wartosc

    return wynik


def wczytaj_zip(sciezka: Path) -> list[pd.DataFrame]:
    """Wiersze stacji Wrocław-Strachowice ze wszystkich plików CSV w archiwum."""
    ramki = []
    with zipfile.ZipFile(sciezka) as archiwum:
        for nazwa in archiwum.namelist():
            kolumny = uklad_kolumn(nazwa)
            if kolumny is None:
                continue
            with archiwum.open(nazwa) as plik:
                surowe = pd.read_csv(plik, header=None, encoding="cp1250", dtype=str, keep_default_na=False)
            if surowe.shape[1] != len(kolumny):
                raise ValueError(
                    f"{sciezka.name}/{nazwa}: {surowe.shape[1]} kolumn, oczekiwano {len(kolumny)} – "
                    "IMGW mógł zmienić format pliku"
                )
            surowe.columns = kolumny
            surowe = surowe[surowe["NSP"].str.strip() == KOD_STACJI]
            if not surowe.empty:
                ramki.append(przelicz(surowe))
    return ramki


def scal(ramki: list[pd.DataFrame]) -> pd.DataFrame:
    """Łączy pliki główne i agregaty terminowe w jeden wiersz na dzień."""
    df = pd.concat(ramki)
    # Każdy dzień ma wpis w pliku głównym i (zwykle) w pliku agregatów – składamy je w jeden wiersz.
    df = df.groupby(level="data").first()
    kolejnosc = [n for n in MAPA_KOLUMN.values() if n in df.columns]
    return df[kolejnosc].sort_index()


# ---------------------------------------------------------------------------
# Podsumowanie
# ---------------------------------------------------------------------------


def wypisz_podsumowanie(df: pd.DataFrame, sciezka: Path) -> None:
    dni_w_zakresie = (df.index.max() - df.index.min()).days + 1
    print()
    print(f"Stacja:  {KOD_STACJI} – Wrocław-Strachowice (IMGW-PIB)")
    print(f"Zakres:  {df.index.min():%Y-%m-%d} → {df.index.max():%Y-%m-%d} ({dni_w_zakresie:,} dni)".replace(",", " "))
    print(f"Wierszy: {len(df):,}".replace(",", " "))

    print()
    print("Kompletność kolumn (dni z wartością / dni w zakresie):")
    for kolumna in df.columns:
        if kolumna == "rodzaj_opadu":
            continue
        ile = int(df[kolumna].notna().sum())
        ostatni = df[kolumna].last_valid_index()
        koniec = f"  ostatnia wartość {ostatni:%Y-%m-%d}" if ostatni is not None else ""
        print(f"  {kolumna:16s} {ile:>7,} ({ile / dni_w_zakresie:6.1%}){koniec}".replace(",", " "))

    kalendarz = pd.date_range(df.index.min(), df.index.max(), freq="D")
    dni_w_dekadzie = pd.Series(1, index=kalendarz).groupby(kalendarz.year // 10 * 10).sum()
    dekada = df.index.year // 10 * 10
    print()
    print("Pokrycie w dekadach (odsetek dni z pomiarem):")
    print("  dekada   tsr     opad")
    for rok in dni_w_dekadzie.index:
        maska = dekada == rok
        tsr = df.loc[maska, "tsr"].notna().sum() / dni_w_dekadzie[rok]
        opad = df.loc[maska, "opad"].notna().sum() / dni_w_dekadzie[rok]
        print(f"  {rok}s  {tsr:6.1%}  {opad:6.1%}")

    print()
    print(f"Zapisano: {sciezka}")
    print("Źródło: Instytut Meteorologii i Gospodarki Wodnej – Państwowy Instytut Badawczy")


def main() -> int:
    """Kod wyjścia: 0 – komplet, 1 – brak wyniku, 2 – wynik niepełny (w *.niepelny.csv)."""
    args = parsuj_argumenty()
    sesja = requests.Session()
    sesja.headers["User-Agent"] = "pobierz-imgw-dzienne/1.0"

    print(f"Szukam plików IMGW dla lat {args.od.year}–{args.do.year}…")
    try:
        pliki = pliki_do_pobrania(sesja, args.od.year, args.do.year)
    except (requests.RequestException, ValueError) as blad:
        print(f"Błąd pobierania listy plików IMGW: {blad}", file=sys.stderr)
        return 1
    if not pliki:
        print("Brak plików IMGW dla podanego zakresu.", file=sys.stderr)
        return 1
    print(f"Plików do przetworzenia: {len(pliki)} (cache: {args.cache})")

    ramki: list[pd.DataFrame] = []
    bledy: list[str] = []
    for i, plik in enumerate(pliki, start=1):
        print(f"  [{i:>3}/{len(pliki)}] {plik}", end="", flush=True)
        try:
            ramki.extend(wczytaj_zip(plik_z_cache(sesja, plik, args.cache, args.odswiez)))
            print()
        except (requests.RequestException, zipfile.BadZipFile, ValueError) as blad:
            print(f"  – BŁĄD: {blad}")
            bledy.append(plik)

    if not ramki:
        print("Nie udało się wczytać żadnych danych dla stacji.", file=sys.stderr)
        return 1

    df = scal(ramki)
    df = df.loc[pd.Timestamp(args.od) : pd.Timestamp(args.do)]
    if df.empty:
        print("Brak danych dla podanego zakresu.", file=sys.stderr)
        return 1

    wypisz_podsumowanie(df, zapisz_wynik(df, args.wyjscie, kompletny=not bledy))

    luki = pd.date_range(df.index.min(), df.index.max(), freq="D").difference(df.index)
    if len(luki):
        print(f"\nUWAGA: w szeregu brakuje {len(luki)} dni, pierwszy: {luki[0]:%Y-%m-%d}", file=sys.stderr)
    if bledy:
        print(f"\nUWAGA: nie udało się przetworzyć {len(bledy)} plików: {', '.join(bledy)}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
