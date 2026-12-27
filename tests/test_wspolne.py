"""Testy src/wspolne.py: ponawianie zapytań i zapis, który nie niszczy dobrych plików."""

from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

import pandas as pd
import pytest
import requests

from conftest import KATALOG_TESTOW, Serwer
from wspolne import pobierz, zapisz_atomowo, zapisz_wynik

URL = "https://serwer/plik"


@pytest.mark.parametrize(
    "awaria",
    [
        503,
        429,
        requests.ConnectionError("brak sieci"),
        requests.Timeout("za wolno"),
        requests.exceptions.ChunkedEncodingError("zerwane w połowie pliku"),
    ],
)
def test_pobierz_ponawia_po_chwilowej_awarii(awaria: object, przerwy: list[float]) -> None:
    serwer = Serwer({URL: [awaria, awaria, b"dane"]})
    assert pobierz(serwer, URL, timeout=5, odstep=10).content == b"dane"
    assert przerwy == [10, 20]  # odstęp rośnie


def test_pobierz_poddaje_sie_po_limicie_prob(przerwy: list[float]) -> None:
    serwer = Serwer({URL: requests.ConnectionError("brak sieci")})
    with pytest.raises(requests.ConnectionError):
        pobierz(serwer, URL, timeout=5, prob=3)
    assert len(serwer.zapytania) == 3

    serwer = Serwer({URL: 503})
    with pytest.raises(requests.HTTPError):
        pobierz(serwer, URL, timeout=5, prob=2)
    assert len(serwer.zapytania) == 2


def test_pobierz_nie_ponawia_gdy_pliku_nie_ma(przerwy: list[float]) -> None:
    serwer = Serwer({})
    with pytest.raises(requests.HTTPError):
        pobierz(serwer, URL, timeout=5)
    assert len(serwer.zapytania) == 1
    assert przerwy == []


def test_przerwany_zapis_zostawia_stary_plik(tmp_path: Path) -> None:
    plik = tmp_path / "folder ąę" / "wynik.csv"
    zapisz_atomowo(plik, lambda p: p.write_text("dobre", encoding="utf-8"))

    def przerwany(p: Path) -> None:
        p.write_text("uci", encoding="utf-8")
        raise KeyboardInterrupt

    with pytest.raises(KeyboardInterrupt):
        zapisz_atomowo(plik, przerwany)
    assert plik.read_text(encoding="utf-8") == "dobre"


def test_plik_otwarty_w_excelu_daje_zrozumialy_komunikat(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    def zablokowany(self: Path, cel: Path) -> None:
        raise PermissionError(13, "Odmowa dostępu")

    monkeypatch.setattr(Path, "replace", zablokowany)
    with pytest.raises(SystemExit, match="zamknij ten plik"):
        zapisz_atomowo(tmp_path / "wynik.csv", lambda p: p.write_text("x", encoding="utf-8"))
    assert list(tmp_path.iterdir()) == []  # plik tymczasowy posprzątany


def test_niepelny_wynik_nie_zastepuje_kompletnego(tmp_path: Path) -> None:
    plik = tmp_path / "dane.csv"
    df = pd.DataFrame({"x": [1.5]}, index=pd.DatetimeIndex(["2024-02-29"], name="data"))
    assert zapisz_wynik(df, plik, kompletny=True) == plik
    assert zapisz_wynik(df * 2, plik, kompletny=False) == tmp_path / "dane.niepelny.csv"
    assert plik.read_text(encoding="utf-8") == "data,x\n2024-02-29,1.5\n"
    assert (tmp_path / "dane.niepelny.csv").read_text(encoding="utf-8") == "data,x\n2024-02-29,3.0\n"


def test_wydruk_do_pliku_w_cp1250_nie_przerywa_skryptu() -> None:
    wynik = subprocess.run(
        [sys.executable, "-c", "import wspolne; print('2001 → 2002 Wrocław')"],
        env=os.environ | {"PYTHONIOENCODING": "cp1250", "PYTHONPATH": str(KATALOG_TESTOW.parent / "src")},
        capture_output=True,
        timeout=60,
        check=False,
    )
    assert wynik.returncode == 0, wynik.stderr
    assert "2001 ? 2002 Wrocław" in wynik.stdout.decode("cp1250")
