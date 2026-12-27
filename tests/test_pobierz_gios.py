"""Testy src/pobierz_gios_pyl.py na atrapie serwera i sztucznych arkuszach o znanej prawdzie."""

from __future__ import annotations

import io
import zipfile
from collections.abc import Callable
from datetime import datetime, timedelta
from pathlib import Path

import numpy as np
import pandas as pd
import pytest
from openpyxl import Workbook

import pobierz_gios_pyl as gios
from conftest import Serwer

WISNIOWA, CONRADA = "DsWrocAlWisn", "DsWrocWybCon"


def arkusz(kody: list[str], wiersze: list[list[object]]) -> bytes:
    """Plik roczny GIOŚ: nagłówek jak w archiwum, potem czas i wartości stacji."""
    skoroszyt = Workbook()
    strona = skoroszyt.active
    for etykieta in ("Nr", "Kod stacji", "Wskaźnik", "Czas uśredniania"):
        strona.append([etykieta, *(kody if etykieta == "Kod stacji" else ["x"] * len(kody))])
    for w in wiersze:
        strona.append(w)
    bufor = io.BytesIO()
    skoroszyt.save(bufor)
    return bufor.getvalue()


def doba(dzien: str, wartosci: list[float | None]) -> list[tuple[datetime, float | None]]:
    """Wyniki godzinne doby: pierwsza godzina ma znacznik 01:00, ostatnia 00:00 następnego dnia."""
    start = datetime.fromisoformat(dzien)
    return [(start + timedelta(hours=g + 1), v) for g, v in enumerate(wartosci)]


def archiwum(**pliki: bytes) -> bytes:
    bufor = io.BytesIO()
    with zipfile.ZipFile(bufor, "w") as z:
        for nazwa, tresc in pliki.items():
            z.writestr(nazwa.lstrip("_").replace("__", ".") + ".xlsx", tresc)
    return bufor.getvalue()


def metadane() -> bytes:
    skoroszyt = Workbook()
    strona = skoroszyt.active
    strona.title = "STACJE"
    strona.append(["Nr", "Kod stacji", "Stary Kod stacji", "Nazwa stacji", "Data uruchomienia", "Data zamknięcia"])
    strona.append([1, WISNIOWA, "DsWrocKorzA, DsWrocWisA", "Wrocław, al. Wiśniowa", datetime(2005, 1, 1), None])
    strona.append([2, CONRADA, None, "Wrocław, wyb. Conrada", datetime(2005, 1, 1), None])
    bufor = io.BytesIO()
    skoroszyt.save(bufor)
    return bufor.getvalue()


# ---- Rozpoznawanie plików i wartości ---------------------------------------------------


def test_lista_archiwum() -> None:
    strona = """
      <a href="/pjp/archives/downloadFile/601" ><b>Wyniki pomiar&oacute;w</b>
         z 2023 roku</a>
      <a href="/pjp/archives/downloadFile/643">Metadane oraz kody stacji</a>
      <a href="/pjp/archives/downloadFile/642">Statystyki z lat 2000-2025</a>"""
    assert gios.lista_archiwum(Serwer({gios.URL_ARCHIWUM: strona})) == ({2023: "601"}, "643")
    with pytest.raises(ValueError, match="GIOŚ mógł zmienić stronę"):
        gios.lista_archiwum(Serwer({gios.URL_ARCHIWUM: "<html>Przerwa</html>"}))


@pytest.mark.parametrize(
    ("nazwa", "rodzaj"),
    [
        ("2024_PM10_1g.xlsx", ("PM10", "1g")),
        ("2010/2010_PM2.5_24g.xlsx", ("PM2.5", "24g")),
        ("2024_PM25_1g.xlsx", ("PM2.5", "1g")),
        ("2024_NO2_1g.xlsx", None),
        ("2024_PM10_1g.xls", None),
        ("2024_Depozycja_PM10_1g.xlsx", None),
    ],
)
def test_rodzaj_pliku(nazwa: str, rodzaj: tuple[str, str] | None) -> None:
    assert gios.rodzaj_pliku(nazwa) == rodzaj


@pytest.mark.parametrize(
    ("komorka", "czas"),
    [
        (datetime(2015, 1, 1, 1), "2015-01-01 01:00"),
        (" 2008-06-30 24:00 ", None),
        ("2008-06-30 13:00", "2008-06-30 13:00"),
        (40179.5, "2010-01-01 12:00"),  # liczba seryjna Excela
        ("Kod stacji", None),
        (None, None),
        (float("nan"), None),
        (7, None),
    ],
)
def test_na_czas(komorka: object, czas: str | None) -> None:
    wynik = gios.na_czas(komorka)
    assert pd.isna(wynik) if czas is None else wynik == pd.Timestamp(czas)


def test_na_liczby_z_przecinkiem_dziesietnym() -> None:
    wynik = gios.na_liczby(pd.Series(["12,5", " 7.1 ", 3, None, "b.d."], dtype=object))
    np.testing.assert_array_equal(wynik, [12.5, 7.1, 3, np.nan, np.nan])


# ---- Doba pomiarowa ----------------------------------------------------------------------


def test_wynik_z_polnocy_nalezy_do_poprzedniej_doby() -> None:
    # 31 grudnia: same dziesiątki, 1 stycznia: same czterdziestki.
    rekordy = doba("2023-12-31", [10.0] * 24) + doba("2024-01-01", [40.0] * 12)
    dlugie = pd.DataFrame(rekordy, columns=["czas_pomiaru", "wartosc"]).assign(kod=WISNIOWA)
    wynik = gios.do_dobowych(dlugie, "1g")
    assert wynik["data"].dt.strftime("%Y-%m-%d").tolist() == ["2023-12-31", "2024-01-01"]
    assert wynik["wartosc"].tolist() == [10, 40]
    assert wynik["n_godzin"].tolist() == [24, 12]


def test_pomiar_dobowy_nie_jest_przesuwany() -> None:
    dlugie = pd.DataFrame({"czas_pomiaru": [datetime(2024, 1, 1)], "kod": [CONRADA], "wartosc": [21.0]})
    wynik = gios.do_dobowych(dlugie, "24g")
    assert wynik["data"].tolist() == [pd.Timestamp("2024-01-01")]
    assert wynik["n_godzin"].isna().all()


def test_wczytaj_arkusz_pomija_naglowek_i_braki() -> None:
    dane = arkusz(["A", "B"], [[datetime(2010, 5, 1), "12,5", None], [datetime(2010, 5, 2), 8, "b.d."]])
    wynik = gios.wczytaj_arkusz(dane, "2010_PM10_24g.xlsx", "PM10", "24g")
    assert list(wynik.columns) == gios.KOLUMNY_CACHE
    assert wynik[["kod", "wskaznik", "czas", "wartosc"]].to_numpy().tolist() == [
        ["A", "PM10", "24g", 12.5],
        ["A", "PM10", "24g", 8.0],
    ]
    with pytest.raises(ValueError, match="brak wierszy z datami"):
        gios.wczytaj_arkusz(arkusz(["A"], []), "2010_PM10_24g.xlsx", "PM10", "24g")
    with pytest.raises(ValueError, match="Kod stacji"):
        gios.wczytaj_arkusz(metadane(), "2010_PM10_24g.xlsx", "PM10", "24g")


# ---- Archiwum, metadane i API ---------------------------------------------------------------


def test_rok_archiwum_drugi_raz_z_cache(tmp_path: Path) -> None:
    adres = gios.URL_PLIKU.format("77")
    plik = archiwum(_2010_PM10_24g=arkusz(["A"], [[datetime(2010, 5, 1), 12.5]]), _2010_NO2_24g=b"inny wskaznik")
    serwer = Serwer({adres: plik})
    pierwszy = gios.dane_roku_archiwum(serwer, 2010, "77", tmp_path, odswiez=False)
    drugi = gios.dane_roku_archiwum(serwer, 2010, "77", tmp_path, odswiez=False)
    assert serwer.adresy() == [adres]
    assert drugi["data"].tolist() == [pd.Timestamp("2010-05-01")] == pierwszy["data"].tolist()
    assert drugi["wartosc"].tolist() == [12.5]
    gios.dane_roku_archiwum(serwer, 2010, "77", tmp_path, odswiez=True)
    assert len(serwer.zapytania) == 2


def test_archiwum_bez_pylu_jest_bledem(tmp_path: Path) -> None:
    serwer = Serwer({gios.URL_PLIKU.format("77"): archiwum(_2010_NO2_24g=b"x")})
    with pytest.raises(ValueError, match="nie ma plików PM10/PM2,5"):
        gios.dane_roku_archiwum(serwer, 2010, "77", tmp_path, odswiez=False)
    assert list(tmp_path.iterdir()) == []


def test_metadane_i_stare_kody_stacji(tmp_path: Path) -> None:
    serwer = Serwer({gios.URL_PLIKU.format("643"): metadane()})
    df = gios.wczytaj_metadane(serwer, "643", tmp_path, odswiez=False)
    assert df.loc[CONRADA, "nazwa"] == "Wrocław, wyb. Conrada"
    assert gios.mapa_kodow(df) == {"DsWrocKorzA": WISNIOWA, "DsWrocWisA": WISNIOWA}


def test_zmienione_metadane_daja_komunikat(tmp_path: Path) -> None:
    skoroszyt = Workbook()
    skoroszyt.active.title = "STACJE"
    skoroszyt.active.append(["Code", "Name"])
    skoroszyt.save(tmp_path / "metadane_stacji.xlsx")
    with pytest.raises(ValueError, match="GIOŚ mógł zmienić format"):
        gios.wczytaj_metadane(Serwer({}), "643", tmp_path, odswiez=False)


def rekordy_api(stanowisko: str, rekordy: list[tuple[datetime, float | None]]) -> list[dict]:
    return [{"Kod stanowiska": stanowisko, "Data": f"{t:%Y-%m-%d %H:%M:%S}", "Wartość": v} for t, v in rekordy]


@pytest.fixture
def api() -> dict[str, object]:
    """API GIOŚ: dwie stacje; Wiśniowa mierzy PM10 (godzinowo, dwie strony wyników) i NO2."""
    godziny = rekordy_api(f"{WISNIOWA}-PM10-1g", doba("2026-03-29", [30.0] * 24) + doba("2026-03-30", [50.0] * 20))
    manualne = rekordy_api(f"{CONRADA}-PM10-24g", [(datetime(2026, 3, 29), 33.0), (datetime(2026, 3, 30), None)])

    def strony(params: dict) -> dict:
        n = params["page"]
        return {"Lista": godziny[:30] if n == 0 else godziny[30:], "totalPages": 2}

    def stanowisko(kod: str, numer: int) -> dict:
        return {"Wskaźnik - kod": kod, "Identyfikator stanowiska": numer}

    return {
        f"{gios.URL_API}/station/findAll": {
            "Lista stacji": [
                {"Kod stacji": WISNIOWA, "Identyfikator stacji": 1},
                {"Kod stacji": CONRADA, "Identyfikator stacji": 2},
            ],
            "totalPages": 1,
        },
        f"{gios.URL_API}/station/sensors/1": {"Lista": [stanowisko("PM10", 11), stanowisko("NO2", 12)]},
        f"{gios.URL_API}/station/sensors/2": {"Lista": [stanowisko("PM10", 21)]},
        f"{gios.URL_API}/archivalData/getDataBySensor/11": strony,
        f"{gios.URL_API}/archivalData/getDataBySensor/21": {"Lista": manualne, "totalPages": 1},
    }


def test_dane_z_api(api: dict[str, object], przerwy: list[float], capsys: pytest.CaptureFixture) -> None:
    serwer = Serwer(api)
    stanowiska = gios.stanowiska_api(serwer, [WISNIOWA, CONRADA, "DsNieMa"], ["PM10"])
    assert stanowiska == [(WISNIOWA, 11), (CONRADA, 21)]
    assert "brak stacji DsNieMa" in capsys.readouterr().err

    df = gios.dane_roku_api(serwer, 2026, stanowiska, datetime(2026, 4, 1))
    wynik = {(k, f"{d:%m-%d}"): (c, w, n) for d, k, _, c, w, n in df.itertuples(index=False)}
    # Zmiana czasu 29 marca nic nie zmienia: GIOŚ podaje godziny w CET.
    assert wynik[WISNIOWA, "03-29"] == ("1g", 30, 24)
    assert wynik[WISNIOWA, "03-30"] == ("1g", 50, 20)
    assert wynik[CONRADA, "03-29"][:2] == ("24g", 33)
    assert (CONRADA, "03-30") not in wynik
    zakres = next(p for u, p in serwer.zapytania if u.endswith("/11"))
    assert (zakres["dateFrom"], zakres["dateTo"]) == ("2026-01-01 01:00", "2026-04-01 00:00")


# ---- Łączenie źródeł --------------------------------------------------------------------------


def pomiary(*wiersze: tuple) -> pd.DataFrame:
    df = pd.DataFrame(wiersze, columns=["data", "kod", "czas", "typ", "wartosc", "n_godzin"])
    return df.assign(data=pd.to_datetime(df["data"]), wskaznik="PM10")


def test_scal_uzupelnia_luki_drugim_pomiarem_i_archiwum_ma_pierwszenstwo() -> None:
    dane = pomiary(
        ("2019-12-31", "A", "24g", "archiwum", 5.0, None),
        ("2020-01-01", "A", "24g", "archiwum", 10.0, None),
        ("2020-01-02", "A", "24g", "archiwum", 20.0, None),
        ("2020-01-02", "A", "24g", "api", 21.0, None),
        ("2020-01-02", "A", "1g", "archiwum", 99.0, 24),
        ("2020-01-03", "A", "1g", "archiwum", 30.004, 18),
        ("2020-01-04", "A", "1g", "archiwum", 40.0, 17),  # za mało godzin
    )
    wynik = gios.scal(dane, {}, ["A"], ["PM10"], 18)
    assert wynik["wartosc"].tolist() == [5, 10, 20, 30]
    assert wynik["zrodlo"].tolist() == ["archiwum-24g"] * 3 + ["archiwum-1g"]
    assert wynik["n_godzin"].tolist() == [pd.NA, pd.NA, pd.NA, 18]


def test_scal_stary_i_nowy_kod_tej_samej_stacji() -> None:
    dane = pomiary(
        ("2015-01-01", "stary", "1g", "archiwum", 10.0, 20),
        ("2015-01-01", "A", "1g", "archiwum", 11.0, 23),
        ("2015-01-01", "obca", "1g", "archiwum", 99.0, 24),
    )
    wynik = gios.scal(dane, {"stary": "A"}, ["A"], ["PM10"], 18)
    assert wynik[["stacja", "wartosc"]].to_numpy().tolist() == [["A", 11.0]]  # pełniejsza doba


# ---- Cały skrypt --------------------------------------------------------------------------------


@pytest.fixture
def serwer(api: dict[str, object]) -> Serwer:
    """Archiwum 2024–2025 (pomiar manualny) i rok 2026 z API."""
    lata = {2024: "24", 2025: "25"}
    odnosniki = [f'<a href="/x/downloadFile/{i}">Wyniki pomiarów z {rok} roku</a>' for rok, i in lata.items()]
    strony: dict[str, object] = {
        gios.URL_ARCHIWUM: "".join([*odnosniki, '<a href="/x/downloadFile/643">Metadane</a>']),
        gios.URL_PLIKU.format("643"): metadane(),
    }
    for rok, i in lata.items():
        dni = [[datetime(rok, 7, d), float(rok - 2000), float(d)] for d in (1, 2, 3)]
        strony[gios.URL_PLIKU.format(i)] = archiwum(**{f"_{rok}_PM10_24g": arkusz(["DsWrocKorzA", CONRADA], dni)})
    return Serwer(strony | api)


def argumenty(folder: Path) -> tuple[object, ...]:
    return ("--od", "2024-01-01", "--do", "2026-12-31", "--wskazniki", "PM10",
            "--wyjscie", folder / "pyl.csv", "--cache", folder / "cache")  # fmt: skip


def test_caly_skrypt(serwer: Serwer, uruchom: Callable, tmp_path: Path, capsys: pytest.CaptureFixture) -> None:
    assert uruchom(gios, serwer, *argumenty(tmp_path)) == 0
    df = pd.read_csv(tmp_path / "pyl.csv")
    assert list(df.columns) == ["data", "stacja", "wskaznik", "wartosc", "zrodlo", "n_godzin"]
    wisniowa = df[df["stacja"] == WISNIOWA].set_index("data")
    assert wisniowa["wartosc"].to_dict() == {
        **{f"2024-07-0{d}": 24 for d in (1, 2, 3)},
        **{f"2025-07-0{d}": 25 for d in (1, 2, 3)},
        "2026-03-29": 30,
        "2026-03-30": 50,
    }
    assert wisniowa["zrodlo"].tolist() == ["archiwum-24g"] * 6 + ["api-1g"] * 2
    assert "8 dni z 638" in capsys.readouterr().out


def test_nieudany_rok_nie_niszczy_kompletnych_danych(serwer: Serwer, uruchom: Callable, tmp_path: Path) -> None:
    assert uruchom(gios, serwer, *argumenty(tmp_path)) == 0
    kompletny = (tmp_path / "pyl.csv").read_bytes()
    serwer.strony[f"{gios.URL_API}/station/findAll"] = 500
    assert uruchom(gios, serwer, *argumenty(tmp_path)) == 2
    assert (tmp_path / "pyl.csv").read_bytes() == kompletny
    assert pd.read_csv(tmp_path / "pyl.niepelny.csv")["data"].max() == "2025-07-03"


def test_rok_znikajacy_z_listy_archiwum_jest_bledem(serwer: Serwer, uruchom: Callable, tmp_path: Path) -> None:
    serwer.strony[gios.URL_ARCHIWUM] = str(serwer.strony[gios.URL_ARCHIWUM]).replace("2024 roku", "2022 roku")
    assert uruchom(gios, serwer, *argumenty(tmp_path)) == 2
    assert not (tmp_path / "pyl.csv").exists()


def test_bez_api_konczy_na_archiwum(serwer: Serwer, uruchom: Callable, tmp_path: Path) -> None:
    assert uruchom(gios, serwer, *argumenty(tmp_path), "--bez-api") == 0
    assert pd.read_csv(tmp_path / "pyl.csv")["data"].max() == "2025-07-03"
    assert not any(u.startswith(gios.URL_API) for u in serwer.adresy())


def test_nieznana_stacja(serwer: Serwer, uruchom: Callable, tmp_path: Path, capsys: pytest.CaptureFixture) -> None:
    assert uruchom(gios, serwer, *argumenty(tmp_path), "--stacje", "DsHallera") == 1
    assert "Nieznane kody stacji: DsHallera" in capsys.readouterr().err
