"""
Pobiera dobowe stężenia pyłu zawieszonego (PM10 i PM2,5) ze stacji GIOŚ we Wrocławiu
i zapisuje je jako jeden szereg w pliku CSV (format długi: dzień × stacja × wskaźnik).

Domyślne stacje:
    DsWrocAlWisn  Wrocław, al. Wiśniowa – skrzyżowanie z ul. Powstańców Śląskich, tam gdzie
                  al. Hallera przechodzi w al. Wiśniową (stacja komunikacyjna).
                  PM2,5 od 2011 r.; PM10 tylko 2005–2011 (pomiar manualny, bez 2008–2009)
                  i od lipca 2026.
    DsWrocWybCon  Wrocław, wyb. Conrada-Korzeniowskiego (tło miejskie) – najpełniejsza bieżąca
                  seria PM10 we Wrocławiu (od 2011 r.; druga to DsWrocOrzech, od 2012 r.).
W bazie GIOŚ nie ma stacji o nazwie „Hallera” we Wrocławiu – najbliższa jest al. Wiśniowa.

Źródła:
    lata zamknięte  archiwum GIOŚ (powietrze.gios.gov.pl/pjp/archives) – pliki roczne
                    ze wszystkimi stacjami w Polsce, dane zweryfikowane
    lata nowsze     API GIOŚ (api.gios.gov.pl/pjp-api) – dla lat, których nie ma jeszcze
                    w archiwum (zwykle rok bieżący); dane niezweryfikowane

Wartości dobowe:
    24g  pomiar manualny (grawimetryczny), jedna wartość na dobę
    1g   pomiar automatyczny – średnia z wyników godzinnych, liczona tylko gdy jest
         co najmniej 18 godzin (75%, jak w wymaganiach dla średnich dobowych)
GIOŚ podaje godziny w czasie CET (UTC+1) i oznacza nimi KONIEC okresu uśredniania
(01:00 = 00:00–01:00), więc wynik z 00:00 należy do poprzedniej doby.

Gdy dla stacji i wskaźnika są oba pomiary, głównym źródłem jest ten z większą liczbą dni,
a luki uzupełnia drugi. Kolumna „zrodlo” mówi, skąd pochodzi każda wartość.

Kolumny wyniku:
    data       dzień (RRRR-MM-DD)
    stacja     kod stacji GIOŚ (aktualny – stare kody z archiwum są przemapowane)
    wskaznik   PM10 / PM2.5
    wartosc    stężenie [µg/m³]
    zrodlo     archiwum-24g / archiwum-1g / api-1g / api-24g
    n_godzin   liczba wyników godzinnych w średniej (puste dla pomiarów 24g)

Przetworzone dane roczne trafiają do cache (data/gios_cache/dobowe_RRRR.csv.gz) dla wszystkich
stacji w Polsce, więc zmiana stacji nie wymaga ponownego pobierania archiwów (~40 MB/rok).

Przykłady:
    py src/pobierz_gios_pyl.py
    py src/pobierz_gios_pyl.py --stacje DsWrocOrzech --wskazniki PM10 --wyjscie data/orzechowa.csv
    py src/pobierz_gios_pyl.py --od 2011-01-01 --bez-api
    py src/pobierz_gios_pyl.py --odswiez

Z domyślnego pliku korzysta model, dlatego dla innych stacji podaj własne --wyjscie.
Gdy któregoś roku nie uda się pobrać, wynik trafia do *.niepelny.csv, a skrypt zwraca kod 2.
Regulamin GIOŚ pozwala pobierać dane przez API najwyżej dwa razy na godzinę.

Źródło danych: Główny Inspektorat Ochrony Środowiska, Państwowy Monitoring Środowiska.
"""

from __future__ import annotations

import argparse
import html
import io
import re
import sys
import time
import warnings
import zipfile
from datetime import date, datetime
from pathlib import Path

import numpy as np
import pandas as pd
import requests

from wspolne import KATALOG_PROJEKTU, pobierz, zapisz_atomowo, zapisz_wynik

# Część rocznych arkuszy GIOŚ ma nagłówki stron, których openpyxl nie rozumie – bez wpływu na dane.
warnings.filterwarnings("ignore", message="Cannot parse header or footer", module="openpyxl")

URL_ARCHIWUM = "https://powietrze.gios.gov.pl/pjp/archives"
URL_PLIKU = "https://powietrze.gios.gov.pl/pjp/archives/downloadFile/{}"
URL_API = "https://api.gios.gov.pl/pjp-api/v1/rest"

STACJE_DOMYSLNE = ["DsWrocAlWisn", "DsWrocWybCon"]
WSKAZNIKI = ["PM10", "PM2.5"]
MIN_GODZIN = 18
PIERWSZY_ROK_ARCHIWUM = 2000
ROZMIAR_STRONY_API = 2000  # maksimum akceptowane przez API

WYJSCIE_DOMYSLNE = KATALOG_PROJEKTU / "data" / "wroclaw_gios_pyl_dzienne.csv"
CACHE_DOMYSLNY = KATALOG_PROJEKTU / "data" / "gios_cache"

# '2024_PM10_1g.xlsx', '2010_PM2.5_24g.xlsx', '2024_PM25_1g.xlsx'
WZOR_PLIKU = re.compile(r"(?:.*/)?\d{4}_(PM10|PM2\.?5)_(1g|24g)\.xlsx$", re.IGNORECASE)
KOLUMNY_CACHE = ["data", "kod", "wskaznik", "czas", "wartosc", "n_godzin"]


def parsuj_argumenty() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Pobiera dobowe stężenia PM10 i PM2,5 ze stacji GIOŚ i zapisuje do CSV.",
    )
    parser.add_argument(
        "--stacje",
        nargs="+",
        default=STACJE_DOMYSLNE,
        help=f"kody stacji GIOŚ (domyślnie {' '.join(STACJE_DOMYSLNE)})",
    )
    parser.add_argument(
        "--wskazniki",
        nargs="+",
        choices=WSKAZNIKI,
        default=WSKAZNIKI,
        help="wskaźniki (domyślnie PM10 PM2.5)",
    )
    parser.add_argument(
        "--od",
        type=date.fromisoformat,
        default=None,
        help="data początkowa RRRR-MM-DD (domyślnie data uruchomienia najstarszej z wybranych stacji)",
    )
    parser.add_argument(
        "--do",
        type=date.fromisoformat,
        default=date.today(),
        help="data końcowa RRRR-MM-DD, włącznie (domyślnie dzisiaj)",
    )
    parser.add_argument(
        "--min-godzin",
        type=int,
        default=MIN_GODZIN,
        help=f"minimalna liczba wyników godzinnych w średniej dobowej (domyślnie {MIN_GODZIN})",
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
        help=f"katalog cache (domyślnie {CACHE_DOMYSLNY.relative_to(KATALOG_PROJEKTU)})",
    )
    parser.add_argument(
        "--odswiez",
        action="store_true",
        help="pobierz ponownie archiwa i metadane, także te zapisane w cache",
    )
    parser.add_argument(
        "--bez-api",
        action="store_true",
        help="nie pobieraj z API lat, których nie ma jeszcze w archiwum",
    )
    args = parser.parse_args()
    if args.od is not None and args.do < args.od:
        parser.error("--do nie może być wcześniejsze niż --od")
    if not 1 <= args.min_godzin <= 24:
        parser.error("--min-godzin musi być z zakresu 1–24")
    return args


# ---------------------------------------------------------------------------
# Archiwum: lista plików i metadane stacji
# ---------------------------------------------------------------------------


def lista_archiwum(sesja: requests.Session) -> tuple[dict[int, str], str]:
    """Identyfikatory plików archiwum: {rok: id} oraz id pliku metadanych stacji."""
    strona = pobierz(sesja, URL_ARCHIWUM, timeout=60).text
    lata: dict[int, str] = {}
    metadane = None
    for m in re.finditer(r'downloadFile/(\d+)"\s*>(.*?)</a>', strona, re.DOTALL):
        etykieta = re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", m[2]))).strip()
        if rok := re.search(r"Wyniki pomiar\S* z (\d{4}) roku", etykieta):
            lata[int(rok[1])] = m[1]
        elif etykieta.startswith("Metadane"):
            metadane = m[1]
    if not lata or metadane is None:
        raise ValueError("nie rozpoznano listy plików na stronie archiwum – GIOŚ mógł zmienić stronę")
    return lata, metadane


def pobierz_plik(sesja: requests.Session, id_pliku: str) -> bytes:
    """Plik archiwum (~40 MB); serwer GIOŚ potrafi zerwać połączenie, stąd dłuższe odstępy."""
    return pobierz(sesja, URL_PLIKU.format(id_pliku), timeout=900, odstep=10).content


def wczytaj_metadane(sesja: requests.Session, id_pliku: str, cache: Path, odswiez: bool) -> pd.DataFrame:
    """Arkusz STACJE z pliku metadanych GIOŚ (odświeżany co 30 dni)."""
    plik = cache / "metadane_stacji.xlsx"
    stary = plik.exists() and time.time() - plik.stat().st_mtime > 30 * 86400
    if not plik.exists() or odswiez or stary:
        zawartosc = pobierz_plik(sesja, id_pliku)
        zapisz_atomowo(plik, lambda p: p.write_bytes(zawartosc))

    stacje = pd.read_excel(plik, sheet_name="STACJE", engine="openpyxl")
    kolumna = {}
    for nazwa in ("Kod stacji", "Stary Kod", "Nazwa stacji", "Data uruchomienia", "Data zamknięcia"):
        pasujace = [k for k in stacje.columns if str(k).startswith(nazwa)]
        if not pasujace:
            raise ValueError(f"w metadanych stacji brak kolumny „{nazwa}” – GIOŚ mógł zmienić format pliku")
        kolumna[nazwa] = pasujace[0]
    wynik = pd.DataFrame({
        "kod": stacje[kolumna["Kod stacji"]].astype(str).str.strip(),
        "stare_kody": stacje[kolumna["Stary Kod"]].fillna("").astype(str),
        "nazwa": stacje[kolumna["Nazwa stacji"]].astype(str).str.strip(),
        "start": pd.to_datetime(stacje[kolumna["Data uruchomienia"]], errors="coerce"),
        "koniec": pd.to_datetime(stacje[kolumna["Data zamknięcia"]], errors="coerce"),
    })
    return wynik.set_index("kod")


def mapa_kodow(metadane: pd.DataFrame) -> dict[str, str]:
    """Stary kod stacji → aktualny (archiwum do ok. 2015 r. używa starych kodów)."""
    mapa: dict[str, str] = {}
    for kod, stare in metadane["stare_kody"].items():
        for stary in re.split(r"[,;\s]+", stare):
            if stary and stary not in metadane.index:
                mapa[stary] = kod
    return mapa


# ---------------------------------------------------------------------------
# Archiwum: wczytywanie arkuszy rocznych
# ---------------------------------------------------------------------------


def rodzaj_pliku(nazwa: str) -> tuple[str, str] | None:
    """'2024_PM25_1g.xlsx' → ('PM2.5', '1g'); pliki innych wskaźników → None."""
    if m := WZOR_PLIKU.match(nazwa):
        return "PM10" if m[1].upper() == "PM10" else "PM2.5", m[2].lower()
    return None


def na_czas(wartosc: object) -> pd.Timestamp:
    """Komórka z pierwszej kolumny arkusza → znacznik czasu (NaT dla wierszy nagłówka)."""
    if isinstance(wartosc, datetime):
        return pd.Timestamp(wartosc)
    if isinstance(wartosc, str):
        try:
            return pd.Timestamp(wartosc.strip())
        except (ValueError, TypeError):
            return pd.NaT
    if isinstance(wartosc, (int, float)) and 20000 < wartosc < 80000:  # liczba seryjna Excela
        return pd.Timestamp("1899-12-30") + pd.to_timedelta(wartosc, unit="D")
    return pd.NaT


def na_liczby(seria: pd.Series) -> pd.Series:
    """Wartości z arkusza → liczby (część starszych plików ma przecinek dziesiętny w tekście)."""
    seria = seria.map(lambda v: v.replace(",", ".").strip() if isinstance(v, str) else v)
    return pd.to_numeric(seria, errors="coerce")


def do_dobowych(dlugie: pd.DataFrame, czas: str) -> pd.DataFrame:
    """Wyniki (czas_pomiaru, kod, wartosc) → wartości dobowe ze średnią i liczbą godzin."""
    czas_pomiaru = pd.to_datetime(dlugie["czas_pomiaru"]).astype("datetime64[ns]")
    if czas == "1g":
        # Znacznik oznacza koniec godziny: 00:00 zamyka dobę poprzednią.
        # (np.timedelta64 zamiast pd.Timedelta – ten drugi ostrzega przy numpy ≥ 2.5)
        czas_pomiaru = czas_pomiaru - np.timedelta64(1, "h")
    dlugie = dlugie.assign(data=czas_pomiaru.dt.normalize())
    dobowe = dlugie.groupby(["data", "kod"], as_index=False).agg(
        wartosc=("wartosc", "mean"), n_godzin=("wartosc", "size")
    )
    if czas != "1g":
        dobowe["n_godzin"] = pd.NA
    return dobowe


def wczytaj_arkusz(dane: bytes, nazwa: str, wskaznik: str, czas: str) -> pd.DataFrame:
    """Plik roczny GIOŚ (wszystkie stacje) → wartości dobowe w formacie długim."""
    surowe = pd.read_excel(io.BytesIO(dane), header=None, engine="openpyxl")
    etykiety = surowe.iloc[:, 0]
    wiersze_kodow = [i for i, v in etykiety.items() if isinstance(v, str) and v.strip() == "Kod stacji"]
    if not wiersze_kodow:
        raise ValueError(f"{nazwa}: brak wiersza „Kod stacji” – GIOŚ mógł zmienić format pliku")
    wiersz_kodow = wiersze_kodow[0]
    kody = surowe.iloc[wiersz_kodow, 1:].astype(str).str.strip().to_numpy()

    czasy = etykiety.map(na_czas)
    maska = czasy.notna() & (surowe.index > wiersz_kodow)
    if not maska.any():
        raise ValueError(f"{nazwa}: brak wierszy z datami")

    wartosci = surowe.loc[maska].iloc[:, 1:].copy()
    wartosci.columns = range(wartosci.shape[1])
    wartosci["czas_pomiaru"] = czasy[maska].to_numpy()
    dlugie = wartosci.melt(id_vars="czas_pomiaru", var_name="kolumna", value_name="wartosc")
    dlugie = dlugie.dropna(subset=["wartosc"])
    dlugie["wartosc"] = na_liczby(dlugie["wartosc"])
    dlugie = dlugie.dropna(subset=["wartosc"])
    dlugie["kod"] = kody[dlugie["kolumna"].to_numpy(dtype=int)]
    dlugie["czas_pomiaru"] = pd.to_datetime(dlugie["czas_pomiaru"])

    dobowe = do_dobowych(dlugie[["czas_pomiaru", "kod", "wartosc"]], czas)
    dobowe["wskaznik"] = wskaznik
    dobowe["czas"] = czas
    return dobowe[KOLUMNY_CACHE]


def dane_roku_archiwum(
    sesja: requests.Session, rok: int, id_pliku: str, cache: Path, odswiez: bool
) -> pd.DataFrame:
    """Wartości dobowe PM10/PM2,5 ze wszystkich stacji dla jednego roku (z cache albo z archiwum)."""
    plik = cache / f"dobowe_{rok}.csv.gz"
    if plik.exists() and not odswiez:
        return pd.read_csv(plik, parse_dates=["data"])

    with zipfile.ZipFile(io.BytesIO(pobierz_plik(sesja, id_pliku))) as archiwum:
        rodzaje = {n: rodzaj for n in sorted(archiwum.namelist()) if (rodzaj := rodzaj_pliku(n))}
        if not rodzaje:
            raise ValueError(f"w archiwum {rok} nie ma plików PM10/PM2,5 w formacie xlsx")
        ramki = [wczytaj_arkusz(archiwum.read(n), n, *rodzaj) for n, rodzaj in rodzaje.items()]

    dobowe = pd.concat(ramki, ignore_index=True)
    zapisz_atomowo(plik, lambda p: dobowe.to_csv(p, index=False, date_format="%Y-%m-%d", compression="gzip"))
    return dobowe


# ---------------------------------------------------------------------------
# API GIOŚ (lata, których nie ma jeszcze w archiwum)
# ---------------------------------------------------------------------------


def zapytanie_api(sesja: requests.Session, sciezka: str, parametry: dict | None = None) -> dict:
    """Odpowiedź API GIOŚ jako słownik."""
    return pobierz(sesja, f"{URL_API}/{sciezka}", parametry=parametry, timeout=120).json()


def lista_z_odpowiedzi(odpowiedz: dict) -> list[dict]:
    """API zwraca listę pod polską nazwą klucza (różną dla usług) – bierzemy pierwszą listę."""
    return next((v for v in odpowiedz.values() if isinstance(v, list)), [])


def stronicuj(sesja: requests.Session, sciezka: str, parametry: dict) -> list[dict]:
    """Rekordy ze wszystkich stron odpowiedzi API."""
    wynik: list[dict] = []
    strona = 0
    while True:
        odpowiedz = zapytanie_api(sesja, sciezka, {**parametry, "page": strona, "size": ROZMIAR_STRONY_API})
        wynik.extend(lista_z_odpowiedzi(odpowiedz))
        strona += 1
        if strona >= int(odpowiedz.get("totalPages") or 1):
            return wynik
        time.sleep(0.3)


def stanowiska_api(sesja: requests.Session, stacje: list[str], wskazniki: list[str]) -> list[tuple[str, int]]:
    """(kod stacji, id stanowiska) dla wybranych stacji i wskaźników."""
    id_stacji = {
        s["Kod stacji"]: s["Identyfikator stacji"]
        for s in stronicuj(sesja, "station/findAll", {})
    }
    wynik = []
    for kod in stacje:
        if kod not in id_stacji:
            print(f"  API: brak stacji {kod}", file=sys.stderr)
            continue
        for stanowisko in lista_z_odpowiedzi(zapytanie_api(sesja, f"station/sensors/{id_stacji[kod]}")):
            if stanowisko.get("Wskaźnik - kod") in wskazniki:
                wynik.append((kod, stanowisko["Identyfikator stanowiska"]))
    return wynik


def dane_roku_api(
    sesja: requests.Session, rok: int, stanowiska: list[tuple[str, int]], koniec: datetime
) -> pd.DataFrame:
    """Wartości dobowe z API dla jednego roku (okres ≤ 366 dni, jak wymaga API)."""
    od = datetime(rok, 1, 1, 1, 0)  # pierwsza godzina doby 1 stycznia (koniec okresu 00–01)
    do = min(datetime(rok + 1, 1, 1, 0, 0), koniec)
    ramki = []
    for kod_stacji, id_stanowiska in stanowiska:
        rekordy = stronicuj(
            sesja,
            f"archivalData/getDataBySensor/{id_stanowiska}",
            {"dateFrom": f"{od:%Y-%m-%d %H:%M}", "dateTo": f"{do:%Y-%m-%d %H:%M}"},
        )
        if not rekordy:
            continue
        surowe = pd.DataFrame({
            "stanowisko": [r.get("Kod stanowiska", "") for r in rekordy],
            "czas_pomiaru": pd.to_datetime([r.get("Data") for r in rekordy], errors="coerce"),
            "wartosc": pd.to_numeric(pd.Series([r.get("Wartość") for r in rekordy]), errors="coerce"),
        }).dropna(subset=["czas_pomiaru", "wartosc"])
        # 'DsWrocAlWisn-PM10-1g' → wskaźnik PM10, czas 1g
        czesci = surowe["stanowisko"].str.extract(r"-(PM10|PM2\.5)-(1g|24g)$")
        surowe = surowe.assign(wskaznik=czesci[0], czas=czesci[1], kod=kod_stacji).dropna(subset=["wskaznik"])
        for (wskaznik, czas), grupa in surowe.groupby(["wskaznik", "czas"]):
            dobowe = do_dobowych(grupa[["czas_pomiaru", "kod", "wartosc"]], czas)
            ramki.append(dobowe.assign(wskaznik=wskaznik, czas=czas)[KOLUMNY_CACHE])
    if not ramki:
        return pd.DataFrame(columns=KOLUMNY_CACHE)
    return pd.concat(ramki, ignore_index=True)


# ---------------------------------------------------------------------------
# Łączenie źródeł
# ---------------------------------------------------------------------------


def scal(
    dane: pd.DataFrame, mapa: dict[str, str], stacje: list[str], wskazniki: list[str], min_godzin: int
) -> pd.DataFrame:
    """Jeden szereg dobowy na stację i wskaźnik; główne źródło = to z większą liczbą dni."""
    dane = dane.assign(stacja=dane["kod"].map(lambda k: mapa.get(k, k)))
    dane = dane[dane["stacja"].isin(stacje) & dane["wskaznik"].isin(wskazniki)].copy()
    dane["n_godzin"] = pd.to_numeric(dane["n_godzin"], errors="coerce")
    dane = dane[(dane["czas"] != "1g") | (dane["n_godzin"] >= min_godzin)]
    dane["zrodlo"] = dane["typ"] + "-" + dane["czas"]

    # Stary i nowy kod tej samej stacji w jednym pliku – zostaw wiersz z pełniejszą dobą.
    dane = dane.sort_values("n_godzin", ascending=False, na_position="first", kind="stable")
    dane = dane.drop_duplicates(["data", "stacja", "wskaznik", "czas", "typ"])

    glowne = (
        dane.groupby(["stacja", "wskaznik", "czas"], as_index=False)["data"].nunique()
        .sort_values("data", ascending=False, kind="stable")
        .drop_duplicates(["stacja", "wskaznik"])
        .rename(columns={"czas": "czas_glowny"})[["stacja", "wskaznik", "czas_glowny"]]
    )
    dane = dane.merge(glowne, on=["stacja", "wskaznik"])
    dane["priorytet"] = (dane["czas"] != dane["czas_glowny"]).astype(int) * 2 + (dane["typ"] == "api").astype(int)
    dane = dane.sort_values("priorytet", kind="stable").drop_duplicates(["data", "stacja", "wskaznik"])

    wynik = dane[["data", "stacja", "wskaznik", "wartosc", "zrodlo", "n_godzin"]]
    wynik = wynik.assign(wartosc=wynik["wartosc"].round(2), n_godzin=wynik["n_godzin"].astype("Int64"))
    return wynik.sort_values(["stacja", "wskaznik", "data"]).reset_index(drop=True)


# ---------------------------------------------------------------------------
# Podsumowanie
# ---------------------------------------------------------------------------


def wypisz_podsumowanie(df: pd.DataFrame, metadane: pd.DataFrame, sciezka: Path) -> None:
    print()
    serie = []
    for (stacja, wskaznik), grupa in df.groupby(["stacja", "wskaznik"]):
        nazwa = metadane["nazwa"].get(stacja, stacja)
        od, do = grupa["data"].min(), grupa["data"].max()
        dni = (do - od).days + 1
        zrodla = ", ".join(f"{z} {n:,}".replace(",", " ") for z, n in grupa["zrodlo"].value_counts().items())
        print(f"{stacja} {wskaznik:5s} – {nazwa}")
        print(f"    {od:%Y-%m-%d} → {do:%Y-%m-%d}: {len(grupa):,} dni z {dni:,} ({len(grupa) / dni:.1%})".replace(",", " "))
        print(f"    źródła: {zrodla}")
        serie.append((f"{stacja} {wskaznik}", grupa))

    lata = range(df["data"].dt.year.min(), df["data"].dt.year.max() + 1)
    print()
    print("Pokrycie w latach (odsetek dni z wartością):")
    print("  rok   " + "  ".join(f"{etykieta:>19s}" for etykieta, _ in serie))
    for rok in lata:
        dni_roku = 366 if pd.Timestamp(rok, 1, 1).is_leap_year else 365
        komorki = []
        for _, grupa in serie:
            ile = int((grupa["data"].dt.year == rok).sum())
            komorki.append(f"{ile / dni_roku:19.0%}" if ile else f"{'–':>19s}")
        print(f"  {rok}  " + "  ".join(komorki))

    print()
    print(f"Zapisano: {sciezka}")
    print("Źródło: Główny Inspektorat Ochrony Środowiska (GIOŚ), Państwowy Monitoring Środowiska")


def zbierz_lata(
    sesja: requests.Session, args: argparse.Namespace, pliki_lat: dict[int, str]
) -> tuple[list[pd.DataFrame], list[str]]:
    """Wartości dobowe z archiwum, a dla lat nowszych z API, oraz lista lat, których nie udało się wczytać."""
    ramki: list[pd.DataFrame] = []
    bledy: list[str] = []
    stanowiska: list[tuple[str, int]] | None = None
    teraz = datetime.now().replace(minute=0, second=0, microsecond=0)
    for rok in range(args.od.year, args.do.year + 1):
        print(f"  {rok}", end="", flush=True)
        try:
            if rok in pliki_lat:
                ramka = dane_roku_archiwum(sesja, rok, pliki_lat[rok], args.cache, args.odswiez)
                ramki.append(ramka.assign(typ="archiwum"))
                print(" – archiwum")
            elif min(pliki_lat) < rok < max(pliki_lat):
                raise ValueError("tego roku nie ma na liście archiwum, choć są lata sąsiednie")
            elif rok > max(pliki_lat) and not args.bez_api:
                if stanowiska is None:
                    stanowiska = stanowiska_api(sesja, args.stacje, args.wskazniki)
                ramka = dane_roku_api(sesja, rok, stanowiska, teraz)
                ramki.append(ramka.assign(typ="api"))
                print(f" – API ({len(ramka)} wartości dobowych, dane niezweryfikowane)")
            else:
                print(" – brak w archiwum, pomijam")
        except (requests.RequestException, zipfile.BadZipFile, ValueError, KeyError) as blad:
            print(f" – BŁĄD: {blad}")
            bledy.append(str(rok))
    return ramki, bledy


def main() -> int:
    """Kod wyjścia: 0 – komplet, 1 – brak wyniku, 2 – wynik niepełny (w *.niepelny.csv)."""
    args = parsuj_argumenty()
    sesja = requests.Session()
    sesja.headers["User-Agent"] = "pobierz-gios-pyl/1.0"

    try:
        pliki_lat, id_metadanych = lista_archiwum(sesja)
        metadane = wczytaj_metadane(sesja, id_metadanych, args.cache, args.odswiez)
    except (requests.RequestException, ValueError) as blad:
        print(f"Błąd pobierania listy archiwów GIOŚ: {blad}", file=sys.stderr)
        return 1

    nieznane = [s for s in args.stacje if s not in metadane.index]
    if nieznane:
        print(f"Nieznane kody stacji: {', '.join(nieznane)} (sprawdź metadane GIOŚ)", file=sys.stderr)
        return 1
    for kod in args.stacje:
        wiersz = metadane.loc[kod]
        koniec = f"{wiersz['koniec']:%Y-%m-%d}" if pd.notna(wiersz["koniec"]) else "działa"
        print(f"Stacja {kod}: {wiersz['nazwa']} ({wiersz['start']:%Y-%m-%d} – {koniec})")

    if args.od is None:
        start = metadane.loc[args.stacje, "start"].min()
        args.od = date(max(start.year if pd.notna(start) else PIERWSZY_ROK_ARCHIWUM, PIERWSZY_ROK_ARCHIWUM), 1, 1)
    print(f"Lata {args.od.year}–{args.do.year}; archiwum GIOŚ do {max(pliki_lat)} r., cache: {args.cache}")

    ramki, bledy = zbierz_lata(sesja, args, pliki_lat)
    if not ramki:
        print("Nie udało się wczytać żadnych danych.", file=sys.stderr)
        return 1

    dane = pd.concat(ramki, ignore_index=True)
    dane["data"] = pd.to_datetime(dane["data"])
    wynik = scal(dane, mapa_kodow(metadane), args.stacje, args.wskazniki, args.min_godzin)
    wynik = wynik[(wynik["data"] >= pd.Timestamp(args.od)) & (wynik["data"] <= pd.Timestamp(args.do))]
    if wynik.empty:
        print("Brak danych dla wybranych stacji i wskaźników.", file=sys.stderr)
        return 1

    wypisz_podsumowanie(wynik, metadane, zapisz_wynik(wynik, args.wyjscie, kompletny=not bledy, index=False))
    if bledy:
        print(f"\nUWAGA: nie udało się przetworzyć lat: {', '.join(bledy)}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
