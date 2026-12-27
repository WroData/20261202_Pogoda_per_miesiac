"""Wspólne narzędzia testów: atrapa serwera HTTP, dzięki której testy nie korzystają z sieci."""

from __future__ import annotations

import json
import sys
from collections.abc import Callable
from pathlib import Path

import pytest
import requests

KATALOG_TESTOW = Path(__file__).resolve().parent
DANE = KATALOG_TESTOW / "dane"


class Serwer:
    """Udaje requests.Session. Strony: adres → treść (bytes, str, dict), kod HTTP, wyjątek,
    funkcja parametrów albo lista kolejnych odpowiedzi. Nieznany adres to 404."""

    def __init__(self, strony: dict[str, object]) -> None:
        self.strony = strony
        self.zapytania: list[tuple[str, dict | None]] = []
        self.headers: dict[str, str] = {}

    def get(self, url: str, params: dict | None = None, timeout: float | None = None) -> requests.Response:
        assert timeout, f"zapytanie bez limitu czasu: {url}"
        self.zapytania.append((url, params))
        tresc = self.strony.get(url, 404)
        if isinstance(tresc, list):
            tresc = tresc.pop(0) if len(tresc) > 1 else tresc[0]
        if isinstance(tresc, Callable):
            tresc = tresc(params)
        if isinstance(tresc, Exception):
            raise tresc
        odpowiedz = requests.Response()
        odpowiedz.url = url
        odpowiedz.status_code = tresc if isinstance(tresc, int) else 200
        if isinstance(tresc, dict):
            tresc = json.dumps(tresc)
        odpowiedz._content = tresc.encode() if isinstance(tresc, str) else tresc if isinstance(tresc, bytes) else b""
        odpowiedz.encoding = "utf-8"
        return odpowiedz

    def adresy(self) -> list[str]:
        """Adresy wszystkich zapytań, w kolejności."""
        return [url for url, _ in self.zapytania]


@pytest.fixture
def przerwy(monkeypatch: pytest.MonkeyPatch) -> list[float]:
    """Wyłącza czekanie między ponowieniami i zapisuje, ile miało trwać."""
    lista: list[float] = []
    monkeypatch.setattr("time.sleep", lista.append)
    return lista


@pytest.fixture
def uruchom(monkeypatch: pytest.MonkeyPatch, przerwy: list[float]) -> Callable[..., int]:
    """Uruchamia main() skryptu z podanymi argumentami i atrapą serwera."""

    def _uruchom(modul: object, serwer: Serwer | None, *argumenty: object) -> int:
        monkeypatch.setattr(sys, "argv", ["skrypt", *map(str, argumenty)])
        monkeypatch.setattr(requests, "Session", lambda: serwer)
        return modul.main()

    return _uruchom


def listing(*nazwy: str) -> str:
    """Strona katalogu w formacie serwera IMGW (Apache)."""
    odnosniki = "".join(f'<tr><td><a href="{n}">{n}</a></td></tr>' for n in nazwy)
    return f'<html><a href="?C=N;O=D">Name</a><a href="/data/">Parent Directory</a><table>{odnosniki}</table></html>'
