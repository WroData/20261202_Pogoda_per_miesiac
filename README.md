# Pogoda we Wrocławiu miesiąc po miesiącu

Dwie analizy WroData na danych publicznych:

1. **Jak ociepliły się poszczególne miesiące?** Średnie miesięczne temperatury od 1951 r. (stacja IMGW Wrocław-Strachowice), trend każdego miesiąca i tabela dekad.
2. **Jaka część poprawy powietrza to efekt ocieplenia?** Model dzienny pyłu PM2,5 i PM10 (stacje GIOŚ) z temperaturą i opóźnieniami.

Wykresy i tabele w repozytorium pokazują stan danych na 31.10.2026.

![Trend każdego miesiąca](wykresy/tsr_trendy_miesiace.png)

![Tabela dekad](wykresy/tsr_miesiace_dekady_tabela.png)

## Struktura

```
|_ src/
|   |_ pobierz_imgw_dzienne.py     temperatury i pogoda, IMGW, od 1951 r.
|   |_ pobierz_gios_pyl.py         pył PM10 i PM2,5, GIOŚ, od 2005 r.
|   |_ wykres_trendy_miesiace.R    → wykresy/tsr_trendy_miesiace.png, wyniki/trendy_miesieczne.csv
|   |_ tabela_tsr_miesiace.R       → tabele lat i dekad: 2 × PNG, wyniki/tsr_miesiace.xlsx
|   |_ model_pm_ocieplenie.R       → wykres i 3 tabele modelu pyłu (poza repozytorium)
|   |_ wskazniki_do_postow.R       → wyniki/wskazniki_do_postow.csv (upały, mróz, śnieg, przymrozki)
|   |_ wspolne.py, wspolne.R, model_pm.R, xlsx.R    moduły używane przez skrypty
|_ tests/                          testy z zamrożonymi danymi z 2.12.2026 i oczekiwanymi wynikami
|_ base_color_map/                 kolory i motyw wykresów WroData
|_ data/                           dane (poza repozytorium, pobierają je skrypty)
|_ wyniki/, wykresy/               tabele i wykresy
```

## Uruchomienie

Potrzebne są Python 3.14 i R 4.6 (na tych wersjach projekt jest testowany).

```powershell
py -m pip install -r requirements.txt
Rscript -e "install.packages('ggplot2')"
```

Wersje pakietów Pythona są przypięte, więc jeśli masz inne projekty, użyj osobnego środowiska (`py -m venv .venv`, a potem `.venv\Scripts\activate`).

Dane (kolejne uruchomienia ok. 2 minuty; pierwsze pobranie archiwum GIOŚ ok. 20 minut i 800 MB transferu):

```powershell
py src/pobierz_imgw_dzienne.py
py src/pobierz_gios_pyl.py
```

Wykresy i wyniki:

```powershell
Rscript src/wykres_trendy_miesiace.R
Rscript src/tabela_tsr_miesiace.R
Rscript src/model_pm_ocieplenie.R
Rscript src/wskazniki_do_postow.R
```

Gdy Windows nie zna polecenia `Rscript`, podaj pełną ścieżkę, np. `& "$env:LOCALAPPDATA\Programs\R\R-4.6.2\bin\Rscript.exe" src/tabela_tsr_miesiace.R`. Opcje skryptów w Pythonie wypisuje `--help`.

IMGW publikuje nowy miesiąc ok. 5. dnia roboczego. Po odświeżeniu danych uruchom wszystkie cztery skrypty R.

### Testy

```powershell
py -m pip install -r requirements-dev.txt
py -m pytest
py -m ruff check
```

Testy nie korzystają z sieci i nie zmieniają `data/`, `wyniki/` ani `wykresy/`. Bez R część w R jest pomijana.

## Jak czytać wyniki

- **Trend to linia dopasowana do 76 lat, a nie różnica dwóch lat.** „+4,5 °C w lutym” nie znaczy, że luty 2026 był o tyle cieplejszy od lutego 1951.
- **Kolejność miesięcy jest niepewna.** Luty ma najwyższy trend, ale jego przewaga nad marcem, sierpniem i styczniem mieści się w przedziale błędu.
- **Model pyłu pokazuje współwystępowanie, a nie czysty skutek temperatury.** Ciepłe zimowe dni są zwykle też wietrzne i deszczowe.

## Źródła danych

- **Pogoda:** Źródłem pochodzenia danych jest Instytut Meteorologii i Gospodarki Wodnej – Państwowy Instytut Badawczy. Dane Instytutu Meteorologii i Gospodarki Wodnej – Państwowego Instytutu Badawczego zostały przetworzone. ([regulamin](https://danepubliczne.imgw.pl/regulations))
- **Pył:** Źródło danych: GIOŚ - EKOINFONET, lata 2005–2026, wybrane stacje, dane przetworzone. ([regulamin](https://powietrze.gios.gov.pl/pjp/content/terms_of_service))

Te same formuły trzeba podać przy każdym dalszym użyciu wykresów i liczb.

Analizę i wykresy przygotowano z pomocą AI (Claude, Anthropic).

Autor: WroData (Krzysztof Karabon)
