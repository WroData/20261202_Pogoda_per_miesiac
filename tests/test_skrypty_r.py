"""Testy części w R: moduły (tests/R/*.R) i całe skrypty uruchamiane tak jak przez użytkownika."""

from __future__ import annotations

import gzip
import os
import shutil
import struct
import subprocess
from pathlib import Path

import numpy as np
import openpyxl
import pandas as pd
import pytest

from conftest import DANE, KATALOG_TESTOW

PROJEKT = KATALOG_TESTOW.parent
WZORCE = KATALOG_TESTOW / "wzorce"


def znajdz_rscript() -> str | None:
    """Rscript ze zmiennej RSCRIPT, z PATH albo z typowych miejsc instalacji w Windows."""
    if znaleziony := os.environ.get("RSCRIPT") or shutil.which("Rscript"):
        return znaleziony
    miejsca = (("ProgramFiles", "R"), ("LOCALAPPDATA", "Programs/R"))
    foldery = [Path(os.environ[zmienna], folder) for zmienna, folder in miejsca if zmienna in os.environ]
    return max((str(p) for f in foldery for p in f.glob("R-*/bin/Rscript.exe")), default=None)


RSCRIPT = znajdz_rscript()
pytestmark = pytest.mark.skipif(RSCRIPT is None, reason="brak R – zainstaluj go albo ustaw zmienną RSCRIPT")


def rscript(*argumenty: object, cwd: Path, **zmienne: str) -> subprocess.Popen:
    return subprocess.Popen(
        [str(RSCRIPT), *map(str, argumenty)],
        cwd=cwd,
        env=os.environ | zmienne,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        encoding="utf-8",
        errors="replace",
    )


@pytest.mark.parametrize("plik", sorted(p.name for p in (KATALOG_TESTOW / "R").glob("test_*.R")))
def test_modul_r(plik: str, tmp_path: Path) -> None:
    folder = KATALOG_TESTOW / "R"
    proces = rscript(folder / plik, cwd=tmp_path, KATALOG_SRC=str(PROJEKT / "src"), KATALOG_TESTOW_R=str(folder))
    wydruk, _ = proces.communicate(timeout=300)
    assert proces.returncode == 0, wydruk
    assert wydruk.rstrip().endswith("OK"), wydruk


# ---- Całe skrypty ------------------------------------------------------------------

MIESIACE = ["Styczeń", "Luty", "Marzec", "Kwiecień", "Maj", "Czerwiec",
            "Lipiec", "Sierpień", "Wrzesień", "Październik", "Listopad", "Grudzień"]  # fmt: skip
SKRYPTY = ("wykres_trendy_miesiace", "tabela_tsr_miesiace", "model_pm_ocieplenie", "wskazniki_do_postow")


def nowy_projekt(folder: Path) -> Path:
    """Kopia projektu z zamrożonymi danymi z 2.12.2026, w folderze ze spacją i polskimi znakami."""
    projekt = folder / "Mój projekt ąę"
    shutil.copytree(PROJEKT / "src", projekt / "src", ignore=shutil.ignore_patterns("__pycache__"))
    shutil.copytree(PROJEKT / "base_color_map", projekt / "base_color_map")
    (projekt / "data").mkdir()
    for zrodlo, cel in (("temperatury", "wroclaw_imgw_dzienne"), ("pyl", "wroclaw_gios_pyl_dzienne")):
        (projekt / "data" / f"{cel}.csv").write_bytes(gzip.decompress((DANE / f"{zrodlo}.csv.gz").read_bytes()))
    return projekt


@pytest.fixture(scope="session")
def projekt(tmp_path_factory: pytest.TempPathFactory) -> Path:
    """Projekt po uruchomieniu wszystkich skryptów (równolegle, z innego folderu niż projekt)."""
    folder = tmp_path_factory.mktemp("e2e")
    kopia = nowy_projekt(folder)
    procesy = {s: rscript(kopia / "src" / f"{s}.R", cwd=folder) for s in SKRYPTY}
    wydruki = {s: p.communicate(timeout=600)[0] for s, p in procesy.items()}
    bledne = {s: wydruki[s] for s, p in procesy.items() if p.returncode}
    assert not bledne, bledne
    return kopia


@pytest.fixture(scope="session")
def dzienne() -> pd.Series:
    df = pd.read_csv(DANE / "temperatury.csv.gz", index_col="data", parse_dates=True)
    return df["tsr"]


@pytest.fixture(scope="session")
def miesieczne(dzienne: pd.Series) -> pd.DataFrame:
    """Średnie pełnych miesięcy (lata × miesiące) policzone niezależnie w pandas."""
    grupy = dzienne.groupby([dzienne.index.year, dzienne.index.month])
    pelne = grupy.size() == [pd.Period(f"{r}-{m}", "M").days_in_month for r, m in grupy.size().index]
    return grupy.mean()[pelne].unstack()


def czytaj_csv(plik: Path) -> pd.DataFrame:
    return pd.read_csv(plik, sep=";", decimal=",", encoding="utf-8-sig")


def test_trendy_zgodne_z_niezaleznym_obliczeniem(projekt: Path, miesieczne: pd.DataFrame) -> None:
    wynik = czytaj_csv(projekt / "wyniki" / "trendy_miesieczne.csv").set_index("miesiac")
    for numer, nazwa in enumerate(MIESIACE, start=1):
        y = miesieczne[numer].dropna()
        nachylenie = np.polyfit(y.index, y, 1)[0]
        assert wynik.loc[nazwa, "trend_dekada"] == pytest.approx(10 * nachylenie, abs=0.0006)
        assert wynik.loc[nazwa, "lata"] == len(y)
    assert wynik["trend_dekada"].is_monotonic_decreasing
    assert (wynik["ci95_dolny"] > 0).all()  # na tym opiera się tytuł „Ociepla się każdy miesiąc”


@pytest.mark.parametrize("nazwa", ["trendy_miesieczne", "pm_ocieplenie_udzial", "pm_ocieplenie_roczne"])
def test_wzorce_wynikow(projekt: Path, nazwa: str) -> None:
    """Wzorce zweryfikowane: te same wyniki dał osobny program w numpy. Wyjątek: granice przedziału
    udziału pochodzą z losowań, więc są tylko zapisem obecnego działania."""
    wynik, wzorzec = (czytaj_csv(f / f"{nazwa}.csv") for f in (projekt / "wyniki", WZORCE))
    pd.testing.assert_frame_equal(wynik, wzorzec, rtol=1e-3, atol=2e-3)


def test_wspolczynniki_modelu(projekt: Path) -> None:
    df = czytaj_csv(projekt / "wyniki" / "pm_ocieplenie_wspolczynniki.csv")
    assert (df["p"] > 0).all()  # bardzo małe p nie jest zaokrąglane do zera
    m1 = df[(df["stacja"] == "DsWrocAlWisn") & (df["model"] == "M1")].set_index("zmienna")["wspolczynnik"]
    theta = m1.filter(like="tsr").sum() / (1 - m1.filter(like="pm_lag").sum())
    assert theta == pytest.approx(-1.2573, abs=1e-3)


def test_wskazniki_do_postow(projekt: Path) -> None:
    """Wzorzec zweryfikowany: policzone osobno w czystym Pythonie z surowych plików ZIP IMGW."""
    df = pd.read_csv(projekt / "wyniki" / "wskazniki_do_postow.csv", sep=";", encoding="utf-8-sig", dtype=str)
    wynik = df.set_index(["wskaznik", "okres"])["wartosc"]
    assert wynik["Dni z tmax ≥ 30 °C"][["1951–1959", "2020–2026", "2026"]].tolist() == ["7,2", "18,6", "22,0"]
    assert wynik["Dni z tmax < 0 °C"][["1951–1959", "2020–2025"]].tolist() == ["26,4", "7,0"]  # 2026 bez grudnia
    assert wynik["Noce z tmin ≥ 20 °C"][["1951–1959", "1990–1999", "2020–2026"]].tolist() == ["0,2", "0,0", "2,1"]
    assert wynik["Dni ze śniegiem na ziemi w lutym"][["1951–1959", "2020–2026"]].tolist() == ["15,6", "3,3"]
    przymrozki = wynik["Ostatni wiosenny dzień z tmin < 0 °C"]
    assert przymrozki[["1951–1959", "2020–2026", "2026"]].tolist() == ["04.05", "26.04", "30.04"]


def test_excel_z_tabela(projekt: Path, dzienne: pd.Series, miesieczne: pd.DataFrame) -> None:
    skoroszyt = openpyxl.load_workbook(projekt / "wyniki" / "tsr_miesiace.xlsx")
    assert skoroszyt.sheetnames == ["Lata", "Dekady", "Opis"]
    lata = {w[0].value: w[1:] for w in skoroszyt["Lata"].iter_rows(min_row=2)}
    assert list(lata) == list(range(1951, 2027))
    for rok, komorki in lata.items():
        for mies, komorka in enumerate(komorki[:12], start=1):
            oczekiwana = miesieczne[mies].get(rok)
            if pd.isna(oczekiwana):
                assert komorka.value is None
            else:
                assert komorka.value == pytest.approx(oczekiwana, abs=0.0501)
    assert lata[1956][12].value == pytest.approx(dzienne["1956"].mean(), abs=0.0501)
    assert lata[2026][12].value is None  # rok jeszcze niepełny

    dekady = {w[0].value: [k.value for k in w[1:]] for w in skoroszyt["Dekady"].iter_rows(min_row=2)}
    assert (min(dekady), max(dekady)) == ("1951–1959", "2020–2026")
    for nazwa, wiersz in dekady.items():
        od, do = map(int, nazwa.split("–"))
        assert wiersz[:12] == pytest.approx(miesieczne.loc[od:do].mean().tolist(), abs=0.0501)


def test_tekst_w_tabeli_jest_czytelny(projekt: Path) -> None:
    def luminancja(argb: str) -> float:
        rgb = [int(argb[i : i + 2], 16) / 255 for i in (2, 4, 6)]
        liniowe = [c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]
        return float(np.dot([0.2126, 0.7152, 0.0722], liniowe))

    def kontrast(a: str, b: str) -> float:
        ciemna, jasna = sorted((luminancja(a), luminancja(b)))
        return (jasna + 0.05) / (ciemna + 0.05)

    arkusz = openpyxl.load_workbook(projekt / "wyniki" / "tsr_miesiace.xlsx")["Lata"]
    for komorka in (k for wiersz in arkusz["B2:N77"] for k in wiersz):
        tlo, tekst = komorka.fill.fgColor.rgb, komorka.font.color.rgb
        assert kontrast(tlo, tekst) >= 4.5, komorka.coordinate  # próg WCAG AA dla zwykłego tekstu


@pytest.mark.parametrize(
    ("nazwa", "rozmiar"),
    [
        ("tsr_trendy_miesiace", (2400, 1800)),
        ("tsr_miesiace_tabela", (1720, 3726)),
        ("tsr_miesiace_dekady_tabela", (1720, 1282)),
        ("pm_ocieplenie", (2200, 1340)),
    ],
)
def test_wykresy_powstaja_w_oczekiwanym_rozmiarze(projekt: Path, nazwa: str, rozmiar: tuple[int, int]) -> None:
    tresc = (projekt / "wykresy" / f"{nazwa}.png").read_bytes()
    assert tresc[:8] == b"\x89PNG\r\n\x1a\n"
    assert struct.unpack(">II", tresc[16:24]) == rozmiar
    assert len(tresc) > 30_000  # pusty wykres ma kilka kilobajtów


def test_brak_danych_i_zla_seria_daja_zrozumialy_blad(tmp_path: Path) -> None:
    projekt = nowy_projekt(tmp_path)
    model = projekt / "src" / "model_pm_ocieplenie.R"
    procesy = [rscript(model, seria, cwd=tmp_path) for seria in ("DsWrocWybCon", "DsNieMa:PM10")]
    wydruki = [p.communicate(timeout=300)[0] for p in procesy]
    assert "STACJA:WSKAŹNIK" in wydruki[0]
    assert "Brak danych PM10 dla stacji DsNieMa" in wydruki[1]

    (projekt / "data" / "wroclaw_imgw_dzienne.csv").unlink()
    proces = rscript(projekt / "src" / "wykres_trendy_miesiace.R", cwd=tmp_path)
    assert "py src/pobierz_imgw_dzienne.py" in proces.communicate(timeout=300)[0]
    assert proces.returncode != 0
    assert not (projekt / "wyniki").exists()
