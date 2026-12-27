# =============================================================================
#  Trendy średniej temperatury miesięcznej we Wrocławiu – 12 paneli (3 × 4)
# =============================================================================
#
#  Wejście:  data/wroclaw_imgw_dzienne.csv     (z src/pobierz_imgw_dzienne.py)
#  Wyjście:  wykresy/tsr_trendy_miesiace.png   – wykres
#            wyniki/trendy_miesieczne.csv      – trend każdego miesiąca
#
#  Dla każdego miesiąca: średnia miesięczna temperatura w kolejnych latach
#  (tylko pełne miesiące) i trend liniowy (MNK) z 95% przedziałem ufności.
#  Trend podany w °C na dekadę.
#
#  Wszystkie panele mają tę samą rozpiętość osi Y (każdy wokół własnego
#  poziomu temperatur), więc nachylenia linii trendu można porównywać wzrokowo.
#
#  Uruchom:  Rscript src/wykres_trendy_miesiace.R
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

PLIK_PNG <- file.path(KATALOG_PROJEKTU, "wykresy", "tsr_trendy_miesiace.png")
PLIK_CSV <- file.path(KATALOG_PROJEKTU, "wyniki", "trendy_miesieczne.csv")

# Kolory: dane – grafit (cienka linia), trend – cegła z rodziny pomarańczowej WroData.
# Kontrast WCAG z tłem #DEDFE1: grafit 6,4:1, cegła 3,6:1; różnią się też jasnością
# i grubością linii, więc są rozróżnialne także przy daltonizmie.
KOLOR_DANE  <- wd_kolory[["grafit"]]
KOLOR_TREND <- wd_kolory[["cegla"]]

MIESIACE <- c("Styczeń", "Luty", "Marzec", "Kwiecień", "Maj", "Czerwiec",
              "Lipiec", "Sierpień", "Wrzesień", "Październik", "Listopad", "Grudzień")

# ---- Dane --------------------------------------------------------------------

miesieczne <- srednie_miesieczne(wczytaj_temperatury())
miesieczne <- miesieczne[miesieczne$pelny, ]
miesieczne$miesiac <- factor(MIESIACE[miesieczne$mies], levels = MIESIACE)

# ---- Trendy ------------------------------------------------------------------

trendy <- do.call(rbind, lapply(split(miesieczne, miesieczne$miesiac), function(d) {
  model <- lm(tsr ~ rok, data = d)
  wsp   <- summary(model)$coefficients["rok", ]
  ci    <- confint(model)["rok", ]
  data.frame(
    miesiac          = d$miesiac[1],
    trend_dekada     = 10 * wsp[["Estimate"]],
    ci95_dolny       = 10 * ci[[1]],
    ci95_gorny       = 10 * ci[[2]],
    p                = wsp[["Pr(>|t|)"]],
    lata             = nrow(d),
    od               = min(d$rok),
    do               = max(d$rok),
    zmiana_w_okresie = wsp[["Estimate"]] * (max(d$rok) - min(d$rok))
  )
}))
rownames(trendy) <- NULL
# Tytuł wykresu mówi, że ociepla się każdy miesiąc.
if (any(trendy$ci95_dolny <= 0)) {
  warning("Nie każdy miesiąc ma istotnie dodatni trend – popraw tytuł wykresu.", call. = FALSE)
}

zapisz_csv_pl(
  transform(trendy[order(-trendy$trend_dekada), ],
            trend_dekada = round(trend_dekada, 3), ci95_dolny = round(ci95_dolny, 3),
            ci95_gorny = round(ci95_gorny, 3), p = signif(p, 3),
            zmiana_w_okresie = round(zmiana_w_okresie, 2)),
  PLIK_CSV
)

# ---- Wspólna rozpiętość osi Y ------------------------------------------------
#  Każdy panel: własny środek, ale ta sama rozpiętość (największa z miesięcy
#  + margines), żeby nachylenia były porównywalne.

zakresy <- do.call(rbind, lapply(split(miesieczne, miesieczne$miesiac), function(d) {
  data.frame(miesiac = d$miesiac[1], dol = min(d$tsr), gora = max(d$tsr))
}))
ROZPIETOSC <- ceiling(max(zakresy$gora - zakresy$dol) + 1.5)
zakresy$srodek <- (zakresy$dol + zakresy$gora) / 2
granice <- rbind(
  data.frame(miesiac = zakresy$miesiac, rok = min(miesieczne$rok), tsr = zakresy$srodek - ROZPIETOSC / 2),
  data.frame(miesiac = zakresy$miesiac, rok = min(miesieczne$rok), tsr = zakresy$srodek + ROZPIETOSC / 2 + 0.8)
)

# Etykieta trendu w lewym górnym rogu każdego panelu
etykiety <- merge(trendy, zakresy, by = "miesiac")
etykiety$tekst <- paste0(liczba_pl(etykiety$trend_dekada, 2, plus = TRUE), " °C / dekadę")
etykiety$y     <- etykiety$srodek + ROZPIETOSC / 2 + 0.8

# ---- Wykres ------------------------------------------------------------------

rok_od <- min(miesieczne$rok)
rok_do <- max(miesieczne$rok)

wykres <- ggplot(miesieczne, aes(rok, tsr)) +
  geom_blank(data = granice) +
  geom_line(aes(colour = "Średnia temperatura miesiąca w danym roku"), linewidth = 0.35) +
  geom_smooth(aes(colour = "Trend liniowy (z 95% przedziałem ufności)"),
              method = "lm", formula = y ~ x, se = TRUE,
              fill = KOLOR_TREND, alpha = 0.22, linewidth = 1.1) +
  geom_text(data = etykiety, aes(x = rok_od, y = y, label = tekst),
            hjust = 0, vjust = 1, size = 3.3, family = FONT, colour = wd_kolory[["tekst"]]) +
  facet_wrap(~ miesiac, nrow = 3, ncol = 4, scales = "free_y") +
  scale_colour_manual(
    values = c("Średnia temperatura miesiąca w danym roku" = KOLOR_DANE,
               "Trend liniowy (z 95% przedziałem ufności)" = KOLOR_TREND),
    name = NULL
  ) +
  scale_x_continuous(breaks = seq(1960, 2020, 20), expand = expansion(mult = c(0.01, 0.02))) +
  scale_y_continuous(labels = function(v) liczba_pl(v, 0), expand = c(0, 0)) +
  labs(
    title = "Ociepla się każdy miesiąc",
    subtitle = sprintf(paste0(
      "Średnia temperatura miesięczna we Wrocławiu (stacja Strachowice), %d–%d, i jej trend liniowy.\n",
      "Każdy panel ma tę samą rozpiętość osi Y (%d °C), więc nachylenia linii można porównywać między miesiącami."),
      rok_od, rok_do, ROZPIETOSC),
    x = NULL, y = "Średnia temperatura [°C]",
    caption = podpis_grafiki("wykres")
  ) +
  theme_wrodata(base_size = 11, base_family = FONT) +
  theme(
    panel.spacing.x = unit(0.9, "lines"),
    panel.spacing.y = unit(0.7, "lines"),
    panel.grid.minor = element_blank(),
    strip.text = element_text(face = "bold", size = 11),
    axis.text = element_text(size = 9),
    legend.key.width = unit(1.2, "cm")
  )

zapisz_wykres(wykres, PLIK_PNG, szerokosc = 12, wysokosc = 9)

# ---- Podsumowanie w konsoli -----------------------------------------------------

cat(sprintf("Trend średniej temperatury miesięcznej, Wrocław-Strachowice %d–%d\n", rok_od, rok_do))
cat(sprintf("%-12s %10s %20s %10s %14s\n", "miesiąc", "°C/dekadę", "95% CI", "p", "zmiana w okr."))
for (i in order(-trendy$trend_dekada)) {
  t <- trendy[i, ]
  cat(sprintf("%-12s %10s %20s %10s %11s °C\n", t$miesiac, liczba_pl(t$trend_dekada, 2, plus = TRUE),
              paste0("[", liczba_pl(t$ci95_dolny, 2), "; ", liczba_pl(t$ci95_gorny, 2), "]"),
              format.pval(t$p, digits = 2, eps = 1e-4), liczba_pl(t$zmiana_w_okresie, 1, plus = TRUE)))
}
cat("\nZapisano:\n ", PLIK_PNG, "\n ", PLIK_CSV, "\n")
