# =============================================================================
#  Liczby do postów: upały, mróz, noce tropikalne, śnieg i przymrozki wg dekad
# =============================================================================
#
#  Wejście:  data/wroclaw_imgw_dzienne.csv       (z src/pobierz_imgw_dzienne.py)
#  Wyjście:  wyniki/wskazniki_do_postow.csv      – wartość w każdej dekadzie i w ostatnim roku
#
#  Średnia na rok liczona jest z lat, które mają komplet dni w miesiącach ważnych
#  dla danego wskaźnika. Dlatego rok bieżący wchodzi do dni upalnych już po lecie,
#  a do dni mroźnych dopiero po grudniu.
#
#  Uruchom:  Rscript src/wskazniki_do_postow.R
# =============================================================================

# Folder src: przy source() i w Rscript obok tego pliku, w RStudio obok otwartego skryptu.
KATALOG_SRC <- Find(function(folder) file.exists(file.path(folder, "wspolne.R")), dirname(c(
  tryCatch(sys.frame(1)$ofile, error = function(e) NULL),
  gsub("~+~", " ", sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)), fixed = TRUE),
  if (requireNamespace("rstudioapi", quietly = TRUE) && rstudioapi::isAvailable()) {
    rstudioapi::getActiveDocumentContext()$path
  },
  "src/."
)))
KATALOG_SRC <- normalizePath(KATALOG_SRC, winslash = "/")
source(file.path(KATALOG_SRC, "wspolne.R"), encoding = "UTF-8")

PLIK_CSV <- file.path(KATALOG_PROJEKTU, "wyniki", "wskazniki_do_postow.csv")

# Dzień roku liczony jak w roku zwykłym, żeby 29 lutego nie przesuwał dat od marca.
dzien_wiosny <- function(data) as.integer(as.Date(paste0("2023-", format(data, "%m-%d"))) - as.Date("2022-12-31"))
data_wiosny  <- function(dzien) format(as.Date("2022-12-31") + dzien, "%d.%m")

# miesiace: te muszą być kompletne, żeby rok się liczył; licz: wartość w jednym roku.
WSKAZNIKI <- list(
  "Dni z tmax ≥ 30 °C"                   = list(miesiace = 5:9,  licz = function(d) sum(d$tmax >= 30)),
  "Dni z tmax < 0 °C"                    = list(miesiace = 1:12, licz = function(d) sum(d$tmax < 0)),
  "Noce z tmin ≥ 20 °C"                  = list(miesiace = 5:9,  licz = function(d) sum(d$tmin >= 20)),
  "Dni ze śniegiem na ziemi w lutym"     = list(miesiace = 2,    licz = function(d) sum(d$snieg[d$mies == 2] > 0)),
  "Ostatni wiosenny dzień z tmin < 0 °C" = list(miesiace = 3:6,  mediana_dat = TRUE, licz = function(d) {
    max(dzien_wiosny(d$data[d$mies %in% 3:6 & d$tmin < 0]))
  })
)

dzienne <- wczytaj_temperatury(kolumny = c("tmax", "tmin", "snieg"))
dzienne <- dzienne[stats::complete.cases(dzienne), ]
lata <- split(dzienne, dzienne$rok)

policz <- function(nazwa) {
  w <- WSKAZNIKI[[nazwa]]
  kompletny <- vapply(lata, function(d) {
    all(table(factor(d$mies, w$miesiace)) == dni_w_miesiacu(d$rok[1], w$miesiace))
  }, logical(1))
  wartosci <- vapply(lata[kompletny], function(d) as.numeric(w$licz(d)), numeric(1))
  rok <- as.integer(names(wartosci))
  opisz <- function(x) if (isTRUE(w$mediana_dat)) data_wiosny(floor(median(x))) else liczba_pl(mean(x))
  grupy <- split(seq_along(rok), rok %/% 10 * 10)
  grupy[[length(grupy) + 1]] <- length(rok)              # ostatni rok osobno
  data.frame(
    wskaznik = nazwa,
    okres    = vapply(grupy, function(i) if (length(i) == 1) paste(rok[i]) else paste(range(rok[i]), collapse = "–"), ""),
    lat      = lengths(grupy),
    wartosc  = vapply(grupy, function(i) opisz(wartosci[i]), "")
  )
}
wynik <- do.call(rbind, lapply(names(WSKAZNIKI), policz))
zapisz_csv_pl(wynik, PLIK_CSV)

for (w in split(wynik, factor(wynik$wskaznik, unique(wynik$wskaznik)))) {
  cat(sprintf("\n%s (%s)\n", w$wskaznik[1], if (grepl("^Ostatni", w$wskaznik[1])) "mediana" else "średnio na rok"))
  cat(sprintf("  %-10s %6s\n", w$okres, w$wartosc), sep = "")
}
cat("\nZapisano:\n ", PLIK_CSV, "\n")
