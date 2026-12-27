# =============================================================================
#  Średnia temperatura miesięczna we Wrocławiu – tabele lata × miesiące
#  oraz dekady × miesiące
# =============================================================================
#
#  Wejście:  data/wroclaw_imgw_dzienne.csv  (z src/pobierz_imgw_dzienne.py)
#  Wyjście:  wyniki/tsr_miesiace.xlsx       – arkusze „Lata”, „Dekady”, „Opis”
#            wykresy/tsr_miesiace_tabela.png        – tabela lata × miesiące
#            wykresy/tsr_miesiace_dekady_tabela.png – tabela dekady × miesiące
#
#  Średnia miesięczna = średnia z dobowych temperatur średnich (kolumna tsr),
#  liczona tylko dla pełnych miesięcy (miesiąc bez kompletu dni zostaje pusty).
#  Kolumna „Cały rok” (w Excelu „Średnia roczna”) = średnia ze wszystkich dni
#  roku, tylko dla pełnych lat.
#
#  Dekady: średnia ze średnich miesięcznych lat danej dekady (kalendarzowej,
#  np. 1960–1969). Skrajne dekady są niepełne – podpis wiersza pokazuje
#  faktyczny zakres lat (np. 1951–1959, 2020–2026).
#
#  Kolory: rozbieżna skala WroData z punktem środkowym 0 °C
#  (granat = mróz, ciepła biel = 0 °C, pomarańcz/brąz = ciepło).
#  Excel i PNG, lata i dekady – wszędzie ta sama funkcja koloru i ten sam
#  zakres skali, więc ta sama temperatura ma zawsze ten sam kolor.
#
#  Uruchom:  Rscript src/tabela_tsr_miesiace.R
# =============================================================================

suppressPackageStartupMessages({
  library(ggplot2)
})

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
source(file.path(KATALOG_SRC, "xlsx.R"), encoding = "UTF-8")

PLIK_XLSX       <- file.path(KATALOG_PROJEKTU, "wyniki", "tsr_miesiace.xlsx")
PLIK_PNG_LATA   <- file.path(KATALOG_PROJEKTU, "wykresy", "tsr_miesiace_tabela.png")
PLIK_PNG_DEKADY <- file.path(KATALOG_PROJEKTU, "wykresy", "tsr_miesiace_dekady_tabela.png")

MIESIACE <- c("Sty", "Lut", "Mar", "Kwi", "Maj", "Cze",
              "Lip", "Sie", "Wrz", "Paź", "Lis", "Gru")
KOLUMNA_ROK <- "Cały\nrok"

# ---- Dane --------------------------------------------------------------------

dzienne    <- wczytaj_temperatury()
miesieczne <- srednie_miesieczne(dzienne)
roczne     <- srednie_roczne(dzienne)
miesieczne$tsr[!miesieczne$pelny] <- NA
roczne$tsr[!roczne$pelny]         <- NA

# ---- Tabela: lata × miesiące -------------------------------------------------

lata <- sort(unique(dzienne$rok))
tabela_lata <- matrix(NA_real_, nrow = length(lata), ncol = 13,
                      dimnames = list(lata, c(MIESIACE, KOLUMNA_ROK)))
tabela_lata[cbind(match(miesieczne$rok, lata), miesieczne$mies)] <- miesieczne$tsr
tabela_lata[match(roczne$rok, lata), 13] <- roczne$tsr
tabela_lata <- round(tabela_lata, 1)

# ---- Tabela: dekady × miesiące -----------------------------------------------
#  Liczone z niezaokrąglonych średnich miesięcznych i rocznych.

miesieczne$dekada <- miesieczne$rok %/% 10 * 10
roczne$dekada     <- roczne$rok %/% 10 * 10
dekady <- sort(unique(miesieczne$dekada))
etykiety_dekad <- vapply(dekady, function(d) {
  sprintf("%d–%d", max(d, min(lata)), min(d + 9, max(lata)))
}, character(1))

srednia_lub_na <- function(x) if (all(is.na(x))) NA_real_ else mean(x, na.rm = TRUE)
tabela_dekady <- matrix(NA_real_, nrow = length(dekady), ncol = 13,
                        dimnames = list(etykiety_dekad, c(MIESIACE, KOLUMNA_ROK)))
liczba_lat <- matrix(0L, nrow = length(dekady), ncol = 13)   # lat z danymi w komórce
for (m in 1:12) {
  d <- miesieczne[miesieczne$mies == m, ]
  tabela_dekady[, m] <- tapply(d$tsr, factor(d$dekada, levels = dekady), srednia_lub_na)
  liczba_lat[, m]    <- tapply(!is.na(d$tsr), factor(d$dekada, levels = dekady), sum)
}
tabela_dekady[, 13] <- tapply(roczne$tsr, factor(roczne$dekada, levels = dekady), srednia_lub_na)
liczba_lat[, 13]    <- tapply(!is.na(roczne$tsr), factor(roczne$dekada, levels = dekady), sum)
tabela_dekady <- round(tabela_dekady, 1)

# Opis niepełnych dekad, np. "1951–1959: 9 lat; 2020–2026: 6–7 lat"
opis_lat <- function(n) {
  n <- range(n[n > 0])
  lata_txt <- if (n[1] == n[2]) n[1] else paste0(n[1], "–", n[2])
  paste(lata_txt, if (n[2] == 1) "rok" else if (n[2] %% 10 %in% 2:4 && !(n[2] %% 100 %in% 12:14)) "lata" else "lat")
}
niepelne <- which(apply(liczba_lat[, 1:12, drop = FALSE], 1, min) < 10)
OPIS_NIEPELNYCH <- paste(sprintf("%s: %s", etykiety_dekad[niepelne],
                                 vapply(niepelne, function(i) opis_lat(liczba_lat[i, 1:12]), character(1))),
                         collapse = "; ")

# ---- Kolory ------------------------------------------------------------------
#  Jedna funkcja dla Excela i PNG: rozbieżna skala WroData, środek w 0 °C,
#  ta sama interpolacja co scale_fill_wd_c("rozbiezna", srodek = 0).
#  Zakres z tabeli rocznej – średnie dekadowe zawsze się w nim mieszczą.

ZAKRES       <- range(tabela_lata, na.rm = TRUE)
KOLORY_SKALI <- wd_skala("rozbiezna")(256)
paleta       <- scales::pal_gradient_n(KOLORY_SKALI)

kolor_temperatury <- function(x) {
  kol <- paleta(scales::rescale_mid(x, to = c(0, 1), from = ZAKRES, mid = 0))
  kol[is.na(x)] <- wd_kolory[["brak_danych"]]
  toupper(substr(kol, 1, 7))
}

# Kolor tekstu w komórce: ten z dwóch (czarny / biały), który ma większy kontrast
# WCAG z wypełnieniem.
luminancja <- function(hex) {
  rgb <- grDevices::col2rgb(hex) / 255
  lin <- ifelse(rgb <= 0.03928, rgb / 12.92, ((rgb + 0.055) / 1.055)^2.4)
  as.numeric(0.2126 * lin[1, ] + 0.7152 * lin[2, ] + 0.0722 * lin[3, ])
}
kontrast <- function(a, b) {
  la <- luminancja(a); lb <- luminancja(b)
  (pmax(la, lb) + 0.05) / (pmin(la, lb) + 0.05)
}
kolor_tekstu <- function(wypelnienie) {
  ifelse(kontrast(wypelnienie, "#000000") >= kontrast(wypelnienie, "#FFFFFF"), "#000000", "#FFFFFF")
}

format_pl <- function(x) ifelse(is.na(x), "", liczba_pl(x))

# ---- Excel -------------------------------------------------------------------

# Numery stylów komórek (od zera, w kolejności z style_xml).
STYL_NAGLOWEK <- 1
STYL_ETYKIETA <- 2
STYL_OPIS_NAGL <- 3
STYL_OPIS <- 4
STYL_TEMP0 <- 5   # od tego numeru: po jednym stylu na parę kolor tła + kolor tekstu

# styles.xml; pary: „#tło #tekst” komórek z temperaturą, w kolejności numerów stylów.
style_xml <- function(pary) {
  tlo_pary   <- sub(" .*", "", pary)
  tekst_pary <- sub(".* ", "", pary)
  kolory_tla <- unique(tlo_pary)
  szare  <- argb(wd_kolory[["tlo"]])
  ciemny <- argb(wd_kolory[["tekst"]])

  czcionka <- function(kolor = NULL, pogrubiona = FALSE) {
    paste0("<font>", if (pogrubiona) "<b/>", '<sz val="11"/>', if (!is.null(kolor)) sprintf('<color rgb="%s"/>', kolor),
           '<name val="Calibri"/><family val="2"/></font>')
  }
  czcionki <- c(czcionka(), czcionka("FFFFFFFF", TRUE), czcionka(ciemny, TRUE),   # 0, 1, 2
                czcionka(ciemny), czcionka("FFFFFFFF"), czcionka("FF000000"))     # 3, 4, 5
  wypelnienie <- function(hex) {
    sprintf('<fill><patternFill patternType="solid"><fgColor rgb="%s"/><bgColor indexed="64"/></patternFill></fill>',
            argb(hex))
  }
  wypelnienia <- c('<fill><patternFill patternType="none"/></fill>',
                   '<fill><patternFill patternType="gray125"/></fill>',
                   wypelnienie(wd_kolory[["grafit"]]),                            # 2: nagłówek
                   wypelnienie(wd_kolory[["tlo"]]),                               # 3: kolumna roku / dekady
                   wypelnienie(kolory_tla))                                       # 4+: temperatury
  krawedz <- function(strona) sprintf('<%1$s style="thin"><color rgb="%2$s"/></%1$s>', strona, szare)
  ramki <- c("<border><left/><right/><top/><bottom/><diagonal/></border>",
             paste0("<border>", paste(krawedz(c("left", "right", "top", "bottom")), collapse = ""), "<diagonal/></border>"))
  xf <- function(numfmt, font, fill, border, wyrownanie = '<alignment horizontal="center" vertical="center"/>') {
    sprintf(paste0('<xf numFmtId="%d" fontId="%d" fillId="%d" borderId="%d" xfId="0" ',
                   'applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1">%s</xf>'),
            numfmt, font, fill, border, wyrownanie)
  }
  zawijaj <- '<alignment vertical="top" wrapText="1"/>'
  komorka <- c('<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>',
               xf(0, 1, 2, 0),                                                    # nagłówek: biały na graficie
               xf(0, 2, 3, 0),                                                    # kolumna roku / dekady
               xf(0, 2, 0, 0, zawijaj),                                           # arkusz Opis: nagłówki
               xf(0, 3, 0, 0, zawijaj),                                           # arkusz Opis: tekst
               xf(164, ifelse(tekst_pary == "#FFFFFF", 4, 5), 3 + match(tlo_pary, kolory_tla), 1))  # temperatury
  lista <- function(nazwa, elementy) {
    sprintf('<%1$s count="%2$d">%3$s</%1$s>', nazwa, length(elementy), paste(elementy, collapse = ""))
  }
  paste0(NAGLOWEK_XML, sprintf('<styleSheet xmlns="%s">', NS_GLOWNA),
         lista("numFmts", '<numFmt numFmtId="164" formatCode="0.0"/>'),
         lista("fonts", czcionki), lista("fills", wypelnienia), lista("borders", ramki),
         lista("cellStyleXfs", '<xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>'),
         lista("cellXfs", komorka),
         lista("cellStyles", '<cellStyle name="Normal" xfId="0" builtinId="0"/>'), "</styleSheet>")
}

# Arkusz z tabelą 12 miesięcy i roku; w nazwach wierszy rok (liczba) albo zakres lat (tekst).
arkusz_tabeli <- function(tabela, naglowek, szerokosc, pary_komorek, pary) {
  n <- nrow(tabela)
  etykiety <- rownames(tabela)
  if (!anyNA(suppressWarnings(as.numeric(etykiety)))) etykiety <- as.numeric(etykiety)
  m <- matrix("", nrow = n + 1, ncol = 14)
  m[1, ] <- komorki(1:14, 1, c(naglowek, MIESIACE, "Średnia roczna"), STYL_NAGLOWEK)
  m[-1, 1] <- komorki(1, seq_len(n) + 1, etykiety, STYL_ETYKIETA)
  for (k in seq_len(ncol(tabela))) {
    m[-1, k + 1] <- komorki(k + 1, seq_len(n) + 1, tabela[, k], STYL_TEMP0 + match(pary_komorek[, k], pary) - 1)
  }
  arkusz_xml(m, szerokosci = c(szerokosc, rep(7, 12), 15), zamroz = TRUE)
}

arkusz_opisu <- function(opis) {
  opis <- rbind(c("Pole", "Opis"), opis)
  n <- nrow(opis)
  arkusz_xml(cbind(komorki(1, seq_len(n), opis[, 1], rep(STYL_OPIS_NAGL, n)),
                   komorki(2, seq_len(n), opis[, 2], c(STYL_OPIS_NAGL, rep(STYL_OPIS, n - 1)))),
             szerokosci = c(16, 110))
}

# arkusze: lista elementów list(nazwa, tabela, naglowek, szerokosc); opis: macierz 2 kolumn.
zapisz_excel <- function(arkusze, opis, plik) {
  # Para „tło tekst” każdej komórki – wspólne style dla wszystkich arkuszy.
  pary_komorek <- lapply(arkusze, function(a) {
    tlo <- kolor_temperatury(as.vector(a$tabela))
    matrix(paste(tlo, kolor_tekstu(tlo)), nrow = nrow(a$tabela))
  })
  pary <- unique(unlist(pary_komorek))
  xml <- Map(function(a, p) arkusz_tabeli(a$tabela, a$naglowek, a$szerokosc, p, pary), arkusze, pary_komorek)
  names(xml) <- vapply(arkusze, `[[`, character(1), "nazwa")
  zapisz_xlsx(c(xml, Opis = arkusz_opisu(opis)), style_xml(pary), plik)
}

# ---- PNG ---------------------------------------------------------------------

# wysokosc_wiersza [cale] i rozmiar_tekstu [mm] dopasowane do liczby wierszy.
zapisz_png <- function(tabela, plik, tytul, podtytul, wysokosc_wiersza, rozmiar_tekstu,
                       rozmiar_osi_y = 8.5) {
  naglowek_cale <- 3.05   # miejsce na tytuł, podtytuł, legendę i podpis
  kolumny <- c(MIESIACE, KOLUMNA_ROK)
  n <- nrow(tabela)
  dl <- data.frame(
    wiersz  = rep(seq_len(n), times = ncol(tabela)),
    kolumna = factor(rep(kolumny, each = n), levels = kolumny),
    tsr     = as.vector(tabela)
  )
  # Odstęp przed ostatnią kolumną (cały rok), żeby oddzielić podsumowanie od miesięcy
  dl$x <- as.integer(dl$kolumna) + ifelse(as.integer(dl$kolumna) == length(kolumny), 0.35, 0)
  dl$etykieta <- format_pl(dl$tsr)
  dl$kolor_tekstu <- kolor_tekstu(kolor_temperatury(dl$tsr))

  wykres <- ggplot(dl, aes(x, wiersz)) +
    geom_tile(aes(fill = tsr), colour = wd_kolory[["tlo"]], linewidth = 0.5,
              width = 1, height = 1) +
    geom_text(aes(label = etykieta, colour = kolor_tekstu), size = rozmiar_tekstu, family = FONT) +
    scale_colour_identity() +
    scale_fill_gradientn(
      colours = KOLORY_SKALI, limits = ZAKRES, na.value = wd_kolory[["brak_danych"]],
      rescaler = function(x, to = c(0, 1), from = range(x, na.rm = TRUE)) {
        scales::rescale_mid(x, to = to, from = from, mid = 0)
      },
      breaks = seq(-10, 25, 5), labels = function(v) paste0(v, " °C"),
      name = "Średnia temperatura miesięczna"
    ) +
    scale_x_continuous(breaks = unique(dl$x), labels = levels(dl$kolumna),
                       position = "top", expand = c(0, 0)) +
    scale_y_reverse(breaks = seq_len(n), labels = rownames(tabela), expand = c(0, 0)) +
    labs(title = tytul, subtitle = podtytul, x = NULL, y = NULL, caption = podpis_grafiki("tabelę")) +
    theme_wrodata(base_size = 11, base_family = FONT) +
    theme(
      # theme_wrodata() ustawia siatkę główną i pomocniczą osobno – wyłączamy obie
      panel.grid.major  = element_blank(),
      panel.grid.minor  = element_blank(),
      axis.text.y       = element_text(size = rozmiar_osi_y),
      axis.text.x.top   = element_text(size = 10, face = "bold", margin = margin(b = 4)),
      legend.key.width  = unit(3.2, "cm"),
      legend.key.height = unit(0.35, "cm"),
      legend.title.position = "top",
      plot.subtitle     = element_text(size = 9.5)
    )
  zapisz_wykres(wykres, plik, szerokosc = 8.6, wysokosc = naglowek_cale + wysokosc_wiersza * n)
}

# ---- Uruchomienie ------------------------------------------------------------

zakres_lat <- sprintf("%d–%d", min(lata), max(lata))

zapisz_excel(
  arkusze = list(
    list(nazwa = "Lata",   tabela = tabela_lata,   naglowek = "Rok",    szerokosc = 8),
    list(nazwa = "Dekady", tabela = tabela_dekady, naglowek = "Dekada", szerokosc = 12)
  ),
  opis = rbind(
    c("Zawartość", "Średnia miesięczna temperatura powietrza [°C] – arkusz „Lata” (każdy rok) i „Dekady”"),
    c("Stacja", "Wrocław-Strachowice (IMGW 351160424)"),
    c("Źródło danych", paste(c(ZRODLO_IMGW, "Dane dobowe z danepubliczne.imgw.pl."), collapse = " ")),
    c("Metoda – lata", "Średnia z dobowych temperatur średnich; tylko pełne miesiące. Średnia roczna – tylko pełne lata."),
    c("Metoda – dekady", paste0("Średnia ze średnich miesięcznych lat w dekadzie kalendarzowej; średnia roczna – z pełnych lat. ",
                                "Niepełne dekady: ", OPIS_NIEPELNYCH, ".")),
    c("Puste komórki", "Miesiąc lub rok bez kompletu danych (np. jeszcze nieopublikowany)"),
    c("Kolory", "Rozbieżna skala WroData, środek 0 °C: granat = mróz, brąz = ciepło; ta sama skala w obu arkuszach"),
    c("Zakres", zakres_lat),
    c("Wygenerowano", format(Sys.Date(), "%Y-%m-%d")),
    c("Autor", paste0("WroData (Krzysztof Karabon). ", przypis_ai("tabelę"), "."))
  ),
  plik = PLIK_XLSX
)

zapisz_png(
  tabela_lata, PLIK_PNG_LATA,
  tytul = "Średnia temperatura miesięczna we Wrocławiu",
  podtytul = sprintf(
    "Stacja Wrocław-Strachowice, %s. Średnia z dobowych temperatur średnich [°C]; szare pola – miesiąc jeszcze bez danych.",
    zakres_lat),
  wysokosc_wiersza = 0.205, rozmiar_tekstu = 2.5
)

zapisz_png(
  tabela_dekady, PLIK_PNG_DEKADY,
  tytul = "Średnia temperatura miesięczna we Wrocławiu w kolejnych dekadach",
  podtytul = sprintf(
    "Stacja Wrocław-Strachowice, %s. Średnia ze średnich miesięcznych w dekadzie [°C].\nNiepełne dekady: %s.",
    zakres_lat, OPIS_NIEPELNYCH),
  wysokosc_wiersza = 0.42, rozmiar_tekstu = 3.6, rozmiar_osi_y = 10
)

cat(sprintf("Lata: %s (%d wierszy), zakres średnich miesięcznych: %s … %s °C\n",
            zakres_lat, length(lata), format_pl(ZAKRES[1]), format_pl(ZAKRES[2])))
cat(sprintf("Dekady: %d wierszy; niepełne – %s\n", length(dekady), OPIS_NIEPELNYCH))
cat(sprintf("Puste komórki: lata %d, dekady %d\n", sum(is.na(tabela_lata)), sum(is.na(tabela_dekady))))
cat("Zapisano:\n ", PLIK_XLSX, "\n ", PLIK_PNG_LATA, "\n ", PLIK_PNG_DEKADY, "\n")
