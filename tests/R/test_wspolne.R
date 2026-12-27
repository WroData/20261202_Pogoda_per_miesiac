# Testy src/wspolne.R
source(file.path(Sys.getenv("KATALOG_TESTOW_R"), "przygotuj.R"), encoding = "UTF-8")

# ---- Daty ----
stopifnot(
  "luty: przestępny, zwykły, 1900 i 2000" = dni_w_miesiacu(c(2024, 2023, 1900, 2000), 2) == c(29, 28, 28, 29),
  "cały rok" = dni_w_miesiacu(2026, 1:12) == c(31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31),
  "lata" = dni_w_roku(c(1900, 2000, 2023, 2024)) == c(365, 366, 365, 366)
)

# ---- Liczby ----
stopifnot(
  "przecinek i minus" = liczba_pl(c(1.25, -3.14159), 2) == c("1,25", "-3,14"),
  "plus tylko przy dodatnich" = liczba_pl(c(0.6, -0.6, 0), 1, plus = TRUE) == c("+0,6", "-0,6", "0,0"),
  "zero bez minusa" = liczba_pl(c(-0.04, -0.4, -0.05), 1) == c("0,0", "-0,4", liczba_pl(-0.05, 1)),
  "zero bez minusa, liczby całkowite" = liczba_pl(-0.3, 0) == "0"
)

# ---- Podpis ----
# Zdania przepisane z regulaminu IMGW, par. 5 ust. 3 i 4 (26.12.2026).
stopifnot("podpis: autor, dwa zdania IMGW, AI" = identical(strsplit(podpis_grafiki("wykres"), "\n")[[1]], c(
  "Autor: WroData (Krzysztof Karabon)",
  "Źródłem pochodzenia danych jest Instytut Meteorologii i Gospodarki Wodnej – Państwowy Instytut Badawczy.",
  "Dane Instytutu Meteorologii i Gospodarki Wodnej – Państwowego Instytutu Badawczego zostały przetworzone.",
  "Analizę i wykres przygotowano z pomocą AI (Claude, Anthropic)"
)))

# ---- Średnie miesięczne i roczne ----
# Znana prawda: w miesiącu m średnia wynosi dokładnie m; 2023-06 bez jednego dnia, 2023-09 bez danych.
d <- dni("2022-01-01", "2024-02-10")
t <- temperatury(d, mies_z(d) + 0)
t$tsr[format(d, "%Y-%m-%d") == "2023-06-15"] <- NA
t <- t[format(t$data, "%Y-%m") != "2023-09", ]
komunikat <- NULL
m <- withCallingHandlers(srednie_miesieczne(t), message = function(w) {
  komunikat <<- conditionMessage(w)
  invokeRestart("muffleMessage")
})
stopifnot(
  "średnia = numer miesiąca" = blisko(m$tsr, m$mies),
  "bez września 2023" = !any(m$rok == 2023 & m$mies == 9),
  "niepełne: czerwiec 2023 i luty 2024" = with(m[!m$pelny, ], paste(rok, mies)) == c("2024 2", "2023 6"),
  "liczba dni bez braków" = m$dni[m$rok == 2023 & m$mies == 6] == 29,
  "komunikat o pominiętych" = trimws(komunikat) == "Pominięte niepełne miesiące: 2023-06, 2023-09, 2024-02"
)
r <- srednie_roczne(t)
stopifnot(
  "rok 2022 pełny, ważony dniami" = r$pelny == c(TRUE, FALSE, FALSE),
  "średnia ze wszystkich dni, nie z miesięcy" = blisko(r$tsr[1], sum(1:12 * dni_w_miesiacu(2022, 1:12)) / 365)
)

# ---- Pliki ----
katalog <- file.path(tempfile("folder ze spacją ąę "), "wyniki")
plik <- file.path(katalog, "tabela.csv")
df <- data.frame(nazwa = c("Łódź", "z \"cytatem\"; i średnikiem", NA), x = c(1.5, -0.25, NA), n = 1:3)
zapisz_csv_pl(df, plik)
bajty <- readBin(plik, "raw", 1000)
oczekiwane <- paste0("\ufeff\"nazwa\";\"x\";\"n\"\n\"Łódź\";\"1,50\";\"1\"\n",
                     "\"z \"\"cytatem\"\"; i średnikiem\";\"-0,25\";\"2\"\n\"\";\"\";\"3\"\n")
stopifnot(
  "CSV: BOM, średnik, przecinek, cudzysłowy, braki puste" = identical(bajty, charToRaw(enc2utf8(oczekiwane))),
  "Excel i R czytają to samo" = blisko(read.csv2(plik, fileEncoding = "UTF-8-BOM")$x, df$x),
  "bez pliku tymczasowego" = list.files(katalog) == "tabela.csv"
)
stopifnot("nieudana podmiana mówi, co zrobić" =
            grepl("zamknij ten plik", blad(podmien_plik(file.path(katalog, "nie ma"), plik))))

stopifnot("brak danych mówi, co uruchomić" =
            grepl("pobierz_imgw_dzienne.py", blad(wczytaj_temperatury(file.path(katalog, "brak.csv")))))
cat("data,tmax,tsr\n1951-01-01,2.5,-6.9\n1951-01-02,3,\n", file = plik)
t <- wczytaj_temperatury(plik)
stopifnot("dane z CSV" = identical(t$tsr, c(-6.9, NA)) && identical(t$mies, c(1L, 1L)) && t$data[2] == as.Date("1951-01-02"))
cat("OK\n")
