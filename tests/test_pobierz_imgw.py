"""Testy src/pobierz_imgw_dzienne.py na atrapie serwera i jednym prawdziwym pliku IMGW."""

from __future__ import annotations

import io
import zipfile
from collections.abc import Callable
from datetime import date
from pathlib import Path

import numpy as np
import pandas as pd
import pytest

import pobierz_imgw_dzienne as imgw
from conftest import DANE, Serwer, listing

BAZA = imgw.URL_DOBOWE
ROK = date.today().year


def wiersz(kolumny: list[str], stacja: str = imgw.KOD_STACJI, **pola: str) -> str:
    """Wiersz pliku IMGW: podane pola, reszta pusta."""
    pola = {"NSP": stacja, "POST": "WROCŁAW-STRACHOWICE"} | pola
    return ",".join(f'"{pola.get(k, "")}"' for k in kolumny)


def dzien(kolumny: list[str], d: str, tsr: str = "1.0", **pola: str) -> str:
    rok, mies, dz = d.split("-")
    return wiersz(kolumny, ROK=rok, MC=mies, DZ=dz, STD=tsr, **pola)


def zip_imgw(**pliki: list[str]) -> bytes:
    """Archiwum z plikami CSV w cp1250 (nazwa → wiersze)."""
    bufor = io.BytesIO()
    with zipfile.ZipFile(bufor, "w") as archiwum:
        for nazwa, wiersze in pliki.items():
            archiwum.writestr(f"{nazwa}.csv", ("\r\n".join(wiersze) + "\r\n").encode("cp1250"))
    return bufor.getvalue()


# ---- Wybór plików ----------------------------------------------------------------


@pytest.mark.parametrize(
    ("nazwa", "zakres"),
    [("1966_1970/", (1966, 1970)), ("2001/", (2001, 2001)), ("s_d_format.txt", None), ("2001", None), ("test/", None)],
)
def test_zakres_katalogu(nazwa: str, zakres: tuple[int, int] | None) -> None:
    assert imgw.zakres_katalogu(nazwa) == zakres


@pytest.fixture
def serwer() -> Serwer:
    return Serwer(
        {
            BAZA + "synop/": listing("2001/", "1966_1970/", f"{ROK}/", "s_d_format.txt"),
            BAZA + "synop/2001/": listing("2001_330_s.zip", "2001_424_s.zip"),
            BAZA + f"synop/{ROK}/": listing(f"{ROK}_02_s.zip", f"{ROK}_01_s.zip", f"{ROK}_01_x.zip"),
            BAZA + "klimat/": listing("1951_1955/", "1961_1965/", "1966_1970/", "k_d_format.txt"),
            BAZA + "klimat/1961_1965/": listing("1964_k.zip", "1965_k.zip"),
        }
    )


def test_przejscie_z_plikow_klimatologicznych_na_synoptyczne(serwer: Serwer) -> None:
    # Rok 1966 jest w obu zbiorach – ma pochodzić z synoptycznego.
    assert imgw.pliki_do_pobrania(serwer, 1964, 1967) == [
        "klimat/1961_1965/1964_k.zip",
        "klimat/1961_1965/1965_k.zip",
        "synop/1966_1970/1966_1970_424_s.zip",
    ]


def test_rok_biezacy_z_plikow_miesiecznych_a_starszy_z_pliku_stacji(serwer: Serwer) -> None:
    assert imgw.pliki_do_pobrania(serwer, 2001, ROK) == [
        "synop/2001/2001_424_s.zip",
        f"synop/{ROK}/{ROK}_01_s.zip",
        f"synop/{ROK}/{ROK}_02_s.zip",
    ]
    assert BAZA + "klimat/" not in serwer.adresy()


def test_zmieniona_strona_imgw_daje_komunikat(uruchom: Callable, tmp_path: Path, capsys: pytest.CaptureFixture) -> None:
    serwer = Serwer({BAZA + "synop/": "<html>Przerwa techniczna</html>"})
    assert uruchom(imgw, serwer, "--wyjscie", tmp_path / "w.csv") == 1
    assert "IMGW mógł zmienić stronę" in capsys.readouterr().err


# ---- Cache -----------------------------------------------------------------------


def test_stary_plik_z_cache_a_swiezy_zawsze_z_serwera(tmp_path: Path, przerwy: list[float]) -> None:
    nowy = zip_imgw(s_d_1=["x"])
    stary, swiezy = "synop/2001/2001_424_s.zip", f"synop/{ROK}/{ROK}_01_s.zip"
    serwer = Serwer({BAZA + stary: nowy, BAZA + swiezy: nowy})
    for sciezka in (stary, swiezy):
        (tmp_path / sciezka).parent.mkdir(parents=True)
        (tmp_path / sciezka).write_bytes(b"z cache")

    assert imgw.plik_z_cache(serwer, stary, tmp_path, odswiez=False).read_bytes() == b"z cache"
    assert imgw.plik_z_cache(serwer, swiezy, tmp_path, odswiez=False).read_bytes() == nowy
    assert serwer.adresy() == [BAZA + swiezy]
    assert imgw.plik_z_cache(serwer, stary, tmp_path, odswiez=True).read_bytes() == nowy


def test_strona_bledu_zamiast_zip_nie_trafia_do_cache(tmp_path: Path) -> None:
    sciezka = "synop/2001/2001_424_s.zip"
    with pytest.raises(zipfile.BadZipFile):
        imgw.plik_z_cache(Serwer({BAZA + sciezka: "<html>Błąd</html>"}), sciezka, tmp_path, odswiez=False)
    assert not (tmp_path / sciezka).exists()


# ---- Wczytywanie -------------------------------------------------------------------


def test_statusy_8_i_9() -> None:
    surowe = pd.DataFrame(
        {
            "ROK": ["2024"] * 4,
            "MC": ["02"] * 4,
            "DZ": ["26", "27", "28", "29"],
            "STD": ["-1.5", ".6", "0", ""],
            "WSTD": ["", "", "8", "8"],  # brak pomiaru, także gdy w polu jest zero
            "SMDB": ["2.4", "0", "", "0"],
            "WSMDB": ["", "9", "9", ""],  # brak opadu, także gdy pole jest puste
            "ROOP": ["S", "", " W ", ""],
        }
    )
    wynik = imgw.przelicz(surowe)
    assert wynik.index[-1] == pd.Timestamp("2024-02-29")
    np.testing.assert_array_equal(wynik["tsr"], [-1.5, 0.6, np.nan, np.nan])
    np.testing.assert_array_equal(wynik["opad"], [2.4, 0, 0, 0])
    assert wynik["rodzaj_opadu"].tolist() == ["S", None, "W", None]


def test_zip_ze_wszystkimi_stacjami(tmp_path: Path) -> None:
    plik = tmp_path / "1955_k.zip"
    plik.write_bytes(
        zip_imgw(
            k_d_01_1955=[
                dzien(imgw.KOLUMNY_K_D, "1955-01-02", "-3.4", TMAX="0.1", PKSN="12"),
                dzien(imgw.KOLUMNY_K_D, "1955-01-02", "9.9", NSP="351160415", POST="ŁÓDŹ"),
            ],
            k_d_t_01_1955=[wiersz(imgw.KOLUMNY_K_D_T, ROK="1955", MC="1", DZ="2", FWS="4.0")],
            opis=["tego pliku skrypt nie zna"],
        )
    )
    wynik = imgw.scal(imgw.wczytaj_zip(plik))
    assert len(wynik) == 1  # plik główny i agregaty składają się w jeden wiersz
    assert wynik.loc["1955-01-02", ["tmax", "tsr", "snieg", "wiatr"]].tolist() == [0.1, -3.4, 12, 4]


def test_zmieniony_uklad_kolumn_jest_bledem(tmp_path: Path) -> None:
    plik = tmp_path / "2001_424_s.zip"
    plik.write_bytes(zip_imgw(s_d_424_2001=["1,2,3"]))
    with pytest.raises(ValueError, match="3 kolumn, oczekiwano 65"):
        imgw.wczytaj_zip(plik)


def test_wzorzec_2001_zgodny_z_oficjalnymi_danymi_miesiecznymi() -> None:
    """Wzorzec zweryfikowany: średnie i sumy z osobnego pliku IMGW (miesieczne/synop/2001_m_s.zip)."""
    df = imgw.scal(imgw.wczytaj_zip(DANE / "2001_424_s.zip"))
    assert len(df) == 365
    miesiac = df.index.month
    srednie = [0.6, 1.2, 3.5, 8.0, 14.8, 15.1, 19.2, 19.2, 12.5, 12.7, 3.4, -1.6]
    opady = [14.0, 17.0, 61.1, 30.9, 45.5, 52.9, 175.0, 57.9, 87.5, 24.1, 33.5, 19.9]
    maksima = [11.5, 13.5, 17.0, 26.1, 26.8, 28.0, 31.0, 31.2, 21.7, 26.2, 17.7, 6.2]
    np.testing.assert_allclose(df["tsr"].groupby(miesiac).mean(), srednie, atol=0.0501)
    np.testing.assert_allclose(df["opad"].groupby(miesiac).sum(), opady, atol=1e-6)
    np.testing.assert_allclose(df["tmax"].groupby(miesiac).max(), maksima, atol=1e-6)


# ---- Cały skrypt -------------------------------------------------------------------


@pytest.fixture
def pelny_serwer(serwer: Serwer) -> Serwer:
    """Rok 2001 z prawdziwego pliku, rok bieżący: styczeń i luty z pliku ze wszystkimi stacjami."""
    serwer.strony[BAZA + "synop/2001/2001_424_s.zip"] = (DANE / "2001_424_s.zip").read_bytes()
    for mies, dni in ((1, 31), (2, 28)):
        serwer.strony[BAZA + f"synop/{ROK}/{ROK}_{mies:02d}_s.zip"] = zip_imgw(
            **{f"s_d_{mies:02d}_{ROK}": [dzien(imgw.KOLUMNY_S_D, f"{ROK}-{mies}-{d}") for d in range(1, dni + 1)]}
        )
    return serwer


def test_caly_skrypt_dwa_razy_daje_ten_sam_plik(pelny_serwer: Serwer, uruchom: Callable, tmp_path: Path) -> None:
    wyjscie = tmp_path / "wynik.csv"
    argumenty = ("--od", "2001-12-30", "--wyjscie", wyjscie, "--cache", tmp_path / "zip")
    assert uruchom(imgw, pelny_serwer, *argumenty) == 0
    pierwszy = wyjscie.read_bytes()
    df = pd.read_csv(wyjscie, index_col="data")
    assert (df.index[0], df.index[-1], len(df)) == ("2001-12-30", f"{ROK}-02-28", 2 + 31 + 28)
    assert list(df.columns[:6]) == ["tmax", "tmin", "tsr", "tmin_grunt", "opad", "rodzaj_opadu"]
    assert uruchom(imgw, pelny_serwer, *argumenty) == 0
    assert wyjscie.read_bytes() == pierwszy


def test_luka_w_szeregu_jest_zglaszana(
    pelny_serwer: Serwer, uruchom: Callable, tmp_path: Path, capsys: pytest.CaptureFixture
) -> None:
    uruchom(imgw, pelny_serwer, "--od", "2001-12-30", "--wyjscie", tmp_path / "w.csv", "--cache", tmp_path / "zip")
    luka = (date(ROK, 1, 1) - date(2002, 1, 1)).days
    assert f"brakuje {luka} dni, pierwszy: 2002-01-01" in capsys.readouterr().err


def test_nieudany_plik_nie_niszczy_kompletnych_danych(
    pelny_serwer: Serwer, uruchom: Callable, tmp_path: Path, capsys: pytest.CaptureFixture
) -> None:
    wyjscie = tmp_path / "wynik.csv"
    argumenty = ("--od", "2001-01-01", "--wyjscie", wyjscie, "--cache", tmp_path / "zip")
    assert uruchom(imgw, pelny_serwer, *argumenty) == 0
    kompletny = wyjscie.read_bytes()

    pelny_serwer.strony[BAZA + f"synop/{ROK}/{ROK}_01_s.zip"] = 503
    assert uruchom(imgw, pelny_serwer, *argumenty) == 2
    assert wyjscie.read_bytes() == kompletny
    assert len(pd.read_csv(tmp_path / "wynik.niepelny.csv")) == 365 + 28
    assert f"{ROK}_01_s.zip" in capsys.readouterr().err


@pytest.mark.parametrize(
    ("od", "do", "komunikat"),
    [("1971-01-01", "1972-12-31", "Brak plików"), ("2001-06-01", "2001-05-01", "wcześniejsze niż --od")],
)
def test_pusty_zakres(
    od: str, do: str, komunikat: str, serwer: Serwer, uruchom: Callable, tmp_path: Path, capsys: pytest.CaptureFixture
) -> None:
    try:
        kod = uruchom(imgw, serwer, "--od", od, "--do", do, "--wyjscie", tmp_path / "w.csv")
    except SystemExit as koniec:  # błąd argumentów zgłasza argparse
        kod = koniec.code
    assert kod != 0
    assert komunikat in capsys.readouterr().err
    assert not (tmp_path / "w.csv").exists()
