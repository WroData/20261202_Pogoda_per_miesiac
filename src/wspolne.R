# =============================================================================
#  Wspólna część skryptów R: ścieżki, kolory, temperatury, średnie, zapis plików
# =============================================================================
#
#  Skrypt ustala KATALOG_SRC (folder tego pliku) i wczytuje go przez source().
#
#  CSV i PNG zapisuje sam R. Pakiety readr i ragg mają własne biblioteki DLL,
#  które Windows (Kontrola inteligentnych aplikacji) potrafi zablokować.
# =============================================================================

# ---- Ścieżki i kolory ----------------------------------------------------------

KATALOG_PROJEKTU <- dirname(KATALOG_SRC)
PLIK_TEMPERATUR  <- file.path(KATALOG_PROJEKTU, "data", "wroclaw_imgw_dzienne.csv")

# Paleta i motyw WroData (kopia wspólnego modułu, żeby projekt działał samodzielnie).
source(file.path(KATALOG_PROJEKTU, "base_color_map", "wrodata_colors.R"), encoding = "UTF-8")
FONT <- wd_rodzina_czcionki()

# ---- Daty i liczby -------------------------------------------------------------

rok_z  <- function(data) as.integer(format(data, "%Y"))
mies_z <- function(data) as.integer(format(data, "%m"))

dni_w_miesiacu <- function(rok, mies) {
  pierwszy <- as.Date(sprintf("%d-%02d-01", rok, mies))
  nastepny <- as.Date(sprintf("%d-%02d-01", rok + mies %/% 12, mies %% 12 + 1))
  as.integer(nastepny - pierwszy)
}

dni_w_roku <- function(rok) {
  as.integer(as.Date(sprintf("%d-01-01", rok + 1)) - as.Date(sprintf("%d-01-01", rok)))
}

# 1.25 → „1,2”; plus = TRUE dodaje znak przy dodatnich. Wartość zaokrąglona do zera
# traci minus („0,0”, a nie „-0,0”).
liczba_pl <- function(x, cyfry = 1, plus = FALSE) {
  s <- formatC(x, format = "f", digits = cyfry, decimal.mark = ",")
  s <- sub("^-(0(,0+)?)$", "\\1", s)
  if (plus) s <- ifelse(x > 0, paste0("+", s), s)
  s
}

# ---- Temperatury ---------------------------------------------------------------

# Dane dobowe IMGW: data, rok, mies i podane kolumny (domyślnie średnia temperatura).
wczytaj_temperatury <- function(plik = PLIK_TEMPERATUR, kolumny = "tsr") {
  if (!file.exists(plik)) {
    stop("Brak pliku ", plik, " – uruchom najpierw: py src/pobierz_imgw_dzienne.py", call. = FALSE)
  }
  dzienne <- read.csv(plik, encoding = "UTF-8")
  data <- as.Date(dzienne$data)
  cbind(data.frame(data = data, rok = rok_z(data), mies = mies_z(data)), dzienne[kolumny])
}

# Średnia każdego miesiąca, liczba dni z pomiarem i znacznik kompletu dni. Niepełne
# miesiące (także te całkiem bez danych) wypisuje, bo analizy je pomijają.
srednie_miesieczne <- function(dzienne) {
  agg <- aggregate(tsr ~ rok + mies, data = dzienne, FUN = function(x) c(mean(x), length(x)))
  wynik <- data.frame(rok = agg$rok, mies = agg$mies, tsr = agg$tsr[, 1], dni = agg$tsr[, 2])
  wynik$pelny <- wynik$dni == dni_w_miesiacu(wynik$rok, wynik$mies)

  poczatek <- as.Date(format(min(dzienne$data), "%Y-%m-01"))
  wszystkie <- format(seq(poczatek, max(dzienne$data), by = "month"), "%Y-%m")
  niepelne <- setdiff(wszystkie, with(wynik[wynik$pelny, ], sprintf("%d-%02d", rok, mies)))
  if (length(niepelne)) message("Pominięte niepełne miesiące: ", paste(niepelne, collapse = ", "))
  wynik
}

# Średnia ze wszystkich dni roku i znacznik kompletu dni.
srednie_roczne <- function(dzienne) {
  agg <- aggregate(tsr ~ rok, data = dzienne, FUN = function(x) c(mean(x), length(x)))
  data.frame(rok = agg$rok, tsr = agg$tsr[, 1], pelny = agg$tsr[, 2] == dni_w_roku(agg$rok))
}

# ---- Zapis plików ----------------------------------------------------------------

# Gotowy plik tymczasowy zastępuje stary dopiero w całości.
podmien_plik <- function(tymczasowy, plik) {
  if (!suppressWarnings(file.rename(tymczasowy, plik))) {
    unlink(tymczasowy)
    stop("Nie można zapisać ", plik, " – zamknij ten plik, jeśli jest otwarty (np. w Excelu).", call. = FALSE)
  }
  invisible(plik)
}

zapisz_utf8 <- function(tekst, plik) {
  dir.create(dirname(plik), recursive = TRUE, showWarnings = FALSE)
  con <- file(plik, "wb")
  on.exit(close(con))
  writeBin(charToRaw(enc2utf8(paste(tekst, collapse = ""))), con)
}

# CSV dla polskiego Excela: UTF-8 z BOM, średnik, przecinek dziesiętny, pola w cudzysłowach.
zapisz_csv_pl <- function(df, plik) {
  pole <- function(x) {
    tekst <- if (is.numeric(x)) format(x, decimal.mark = ",", trim = TRUE, digits = 15) else as.character(x)
    tekst[is.na(x)] <- ""
    paste0("\"", gsub("\"", "\"\"", tekst, fixed = TRUE), "\"")
  }
  wiersze <- c(paste(pole(names(df)), collapse = ";"),
               do.call(paste, c(lapply(unname(as.list(df)), pole), sep = ";")))
  tymczasowy <- paste0(plik, ".part")
  zapisz_utf8(c("\ufeff", paste0(wiersze, "\n")), tymczasowy)
  podmien_plik(tymczasowy, plik)
}

# Zdania o źródle w brzmieniu wymaganym przez regulamin IMGW (danepubliczne.imgw.pl/regulations).
ZRODLO_IMGW <- c(
  "Źródłem pochodzenia danych jest Instytut Meteorologii i Gospodarki Wodnej – Państwowy Instytut Badawczy.",
  "Dane Instytutu Meteorologii i Gospodarki Wodnej – Państwowego Instytutu Badawczego zostały przetworzone."
)
przypis_ai <- function(rodzaj) sprintf("Analizę i %s przygotowano z pomocą AI (Claude, Anthropic)", rodzaj)

# Podpis pod grafiką: autor, źródła, udział AI. rodzaj: „wykres” albo „tabelę”.
podpis_grafiki <- function(rodzaj, zrodla = ZRODLO_IMGW) {
  paste(c(wd_podpis(), zrodla, przypis_ai(rodzaj)), collapse = "\n")
}

# PNG 200 dpi na tle WroData, z podpisem małym drukiem. Bez ragg rysuje cairo, bo domyślne urządzenie Windows
# nie wygładza linii.
zapisz_wykres <- function(wykres, plik, szerokosc, wysokosc) {
  cairo <- function(filename, width, height, units = "in", res = 200, ...) {
    grDevices::png(filename, width = width, height = height, units = units, res = res, type = "cairo", ...)
  }
  dir.create(dirname(plik), showWarnings = FALSE, recursive = TRUE)
  wykres <- wykres + ggplot2::theme(plot.caption = ggplot2::element_text(size = 8))
  ggplot2::ggsave(plik, wykres, device = if (requireNamespace("ragg", quietly = TRUE)) ragg::agg_png else cairo,
                  width = szerokosc, height = wysokosc, units = "in", dpi = 200, bg = wd_kolory[["tlo"]])
}
