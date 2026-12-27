# =============================================================================
#  Jaka część poprawy jakości powietrza we Wrocławiu to efekt ocieplenia klimatu?
# =============================================================================
#
#  Wejście:  data/wroclaw_gios_pyl_dzienne.csv  (z src/pobierz_gios_pyl.py)
#            data/wroclaw_imgw_dzienne.csv      (z src/pobierz_imgw_dzienne.py)
#  Wyjście:  wykresy/pm_ocieplenie.png               – zmierzone vs. scenariusz bez ocieplenia
#            wyniki/pm_ocieplenie_udzial.csv         – udział ocieplenia w spadku stężeń
#            wyniki/pm_ocieplenie_wspolczynniki.csv  – współczynniki modeli (błędy HAC)
#            wyniki/pm_ocieplenie_roczne.csv         – średnie roczne: zmierzone i bez ocieplenia
#
#  Model dzienny (MNK, M1):
#     PM_t = a + Σ_{k=0..7} b_k · tsr_{t−k} + Σ_{k=1..7} f_k · PM_{t−k} + d · czas_t + e_t
#  Trend d obejmuje spadek emisji. Bez niego część tego spadku trafiałaby do wpływu
#  temperatury, bo jedno i drugie zmienia się z roku na rok w tę samą stronę.
#  Długookresowy wpływ trwałej zmiany temperatury o 1 °C:
#     θ = Σ b_k / (1 − Σ f_k)   [µg/m³ na °C]
#
#  Warianty kontrolne (te same zmienne + dodatki):
#     M2 – M1 + efekty miesięcy: sezonowość niezwiązana z temperaturą (długość dnia,
#          wysokość warstwy mieszania), żeby θ nie przejmował całego cyklu rocznego
#     M3 – M2 + osobny wpływ temperatury w sezonie grzewczym (październik–kwiecień)
#
#  Ocieplenie klimatu = trend liniowy średniej temperatury każdego miesiąca w latach
#  1981–ostatni pełny rok (IMGW, Wrocław-Strachowice). Scenariusz „bez ocieplenia”:
#  te same dni, ale temperatura pomniejszona o przyrost trendu od początku serii pyłu;
#  różnica przechodzi przez model razem z opóźnieniami PM (filtr rekurencyjny).
#
#  Udział ocieplenia = nachylenie trendu „wkładu ocieplenia” w średnich rocznych
#                      / nachylenie trendu zmierzonych średnich rocznych (tylko lata pełne).
#  Błędy standardowe: Newey-West (HAC). 95% przedział udziału: 2000 losowań
#  współczynników z N(β̂, V_HAC), trendu temperatury i trendu zmierzonych stężeń.
#
#  Ograniczenia: współczynniki liczone są ze wszystkich dni serii, także
#  z niezweryfikowanych danych roku bieżącego. Ciepłe zimowe dni są zwykle też
#  wietrzne i deszczowe, więc θ nie jest czystym skutkiem temperatury.
#
#  Uruchom:  Rscript src/model_pm_ocieplenie.R
#            Rscript src/model_pm_ocieplenie.R DsWrocWybCon:PM10     (wybrane serie)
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
source(file.path(KATALOG_SRC, "model_pm.R"), encoding = "UTF-8")

PLIK_PYL    <- file.path(KATALOG_PROJEKTU, "data", "wroclaw_gios_pyl_dzienne.csv")
PLIK_PNG    <- file.path(KATALOG_PROJEKTU, "wykresy", "pm_ocieplenie.png")
PLIK_UDZIAL <- file.path(KATALOG_PROJEKTU, "wyniki", "pm_ocieplenie_udzial.csv")
PLIK_WSP    <- file.path(KATALOG_PROJEKTU, "wyniki", "pm_ocieplenie_wspolczynniki.csv")
PLIK_ROCZNE <- file.path(KATALOG_PROJEKTU, "wyniki", "pm_ocieplenie_roczne.csv")

# ---- Serie ---------------------------------------------------------------------

# „STACJA:WSKAŹNIK”. Pierwsza: stacja przy al. Hallera (al. Wiśniowa), która od 2012 r.
# mierzy tylko PM2,5. Najpełniejszą serię PM10 ma wyb. Conrada-Korzeniowskiego.
SERIE_DOMYSLNE <- c("DsWrocAlWisn:PM2.5", "DsWrocWybCon:PM10")
NAZWY_STACJI <- c(
  DsWrocAlWisn = "al. Wiśniowa przy al. Hallera",
  DsWrocWybCon = "wyb. Conrada-Korzeniowskiego",
  DsWrocOrzech = "ul. Orzechowa",
  DsWrocNaGrob = "ul. Na Grobli"
)

argumenty <- commandArgs(trailingOnly = TRUE)
SERIE <- do.call(rbind, lapply(strsplit(if (length(argumenty)) argumenty else SERIE_DOMYSLNE, ":",
                                        fixed = TRUE), function(x) {
  if (length(x) != 2) stop("Serię podaj jako STACJA:WSKAŹNIK, np. DsWrocWybCon:PM10", call. = FALSE)
  data.frame(stacja = x[1], wskaznik = x[2])
}))

procent_pl <- function(x, cyfry = 0) paste0(liczba_pl(100 * x, cyfry), "%")
wskaznik_pl <- function(w) sub(".", ",", w, fixed = TRUE)
nazwa_stacji <- function(kod) ifelse(kod %in% names(NAZWY_STACJI), NAZWY_STACJI[kod], kod)

# ---- Dane i obliczenia -----------------------------------------------------------

if (!file.exists(PLIK_PYL)) {
  stop("Brak pliku ", PLIK_PYL, " – uruchom najpierw: py src/pobierz_gios_pyl.py", call. = FALSE)
}
pyl <- read.csv(PLIK_PYL, encoding = "UTF-8")
pyl$data <- as.Date(pyl$data)
temp <- wczytaj_temperatury()
temp <- temp[!is.na(temp$tsr), ]
trend <- trend_ocieplenia(temp)
trend_dekada <- 10 * mean(trend$na_rok)

seria_pylu <- function(stacja, wskaznik) {
  s <- pyl[pyl$stacja == stacja & pyl$wskaznik == wskaznik & !is.na(pyl$wartosc), ]
  if (!nrow(s)) stop("Brak danych ", wskaznik, " dla stacji ", stacja, " w ", PLIK_PYL, call. = FALSE)
  data.frame(data = s$data, pm = s$wartosc)
}

set.seed(2026)
tabele <- polacz_tabele(Map(function(stacja, wskaznik) {
  analizuj(seria_pylu(stacja, wskaznik), temp, trend, stacja, wskaznik)
}, SERIE$stacja, SERIE$wskaznik))
wyniki <- tabele$wyniki
roczne <- tabele$roczne

# ---- Zapis tabel -------------------------------------------------------------------

zaokraglij <- function(df, cyfry = 4) {
  liczbowe <- vapply(df, is.double, logical(1))
  df[liczbowe] <- lapply(df[liczbowe], round, cyfry)
  df
}
zapisz_csv_pl(zaokraglij(wyniki), PLIK_UDZIAL)
wspolczynniki <- zaokraglij(tabele$wspolczynniki, 5)
wspolczynniki$p <- signif(tabele$wspolczynniki$p, 3)   # po zaokrągleniu do 5 miejsc małe p byłoby zerem
zapisz_csv_pl(wspolczynniki, PLIK_WSP)
zapisz_csv_pl(zaokraglij(roczne, 3), PLIK_ROCZNE)

# ---- Wykres (model M1) ---------------------------------------------------------------

M_WYKRES <- "M1"
glowne <- wyniki[wyniki$model == M_WYKRES, ]
etykieta_serii <- function(stacja, wskaznik) paste0(nazwa_stacji(stacja), " – ", wskaznik_pl(wskaznik))
glowne$seria <- etykieta_serii(glowne$stacja, glowne$wskaznik)
warianty <- aggregate(udzial ~ stacja + wskaznik, wyniki[wyniki$model != M_WYKRES, ], range)
glowne$naglowek <- vapply(seq_len(nrow(glowne)), function(i) {
  w <- warianty$udzial[warianty$stacja == glowne$stacja[i] & warianty$wskaznik == glowne$wskaznik[i], ]
  sprintf("%s\nocieplenie: %s spadku (warianty M2–M3: %s–%s)", glowne$seria[i],
          procent_pl(glowne$udzial[i]), liczba_pl(100 * w[1], 0), procent_pl(w[2]))
}, character(1))

dane_wykresu <- roczne[roczne$model == M_WYKRES, ]
dane_wykresu$naglowek <- glowne$naglowek[match(paste(dane_wykresu$stacja, dane_wykresu$wskaznik),
                                               paste(glowne$stacja, glowne$wskaznik))]
dane_wykresu$naglowek <- factor(dane_wykresu$naglowek, levels = glowne$naglowek)

ZMIERZONE <- "Zmierzone"
BEZ       <- "Bez ocieplenia klimatu (model)"
linie <- rbind(
  data.frame(naglowek = dane_wykresu$naglowek, rok = dane_wykresu$rok,
             pm = dane_wykresu$pm_zmierzone, typ = ZMIERZONE),
  data.frame(naglowek = dane_wykresu$naglowek, rok = dane_wykresu$rok,
             pm = dane_wykresu$pm_bez_ocieplenia, typ = BEZ)
)
linie$typ <- factor(linie$typ, levels = c(ZMIERZONE, BEZ))
konce <- do.call(rbind, lapply(split(linie, list(linie$naglowek, linie$typ), drop = TRUE),
                               function(g) g[which.max(g$rok), ]))
konce$etykieta <- ifelse(konce$typ == ZMIERZONE, "zmierzone", "bez ocieplenia")
# Rozsuń etykiety końcowe, gdy linie kończą się blisko siebie.
konce$pm_etykiety <- konce$pm
for (n in unique(as.character(konce$naglowek))) {
  i <- which(konce$naglowek == n)
  if (abs(diff(konce$pm[i])) < 2.5) {
    konce$pm_etykiety[i] <- mean(konce$pm[i]) + ifelse(konce$typ[i] == BEZ, 1.4, -1.4)
  }
}

KOLOR_ZMIERZONE <- wd_kolory[["grafit"]]
KOLOR_BEZ       <- wd_kolory[["cegla"]]
KOLOR_WKLAD     <- wd_kolory[["zloty"]]

lata_pylu <- range(unlist(Map(function(stacja, wskaznik) rok_z(seria_pylu(stacja, wskaznik)$data),
                              SERIE$stacja, SERIE$wskaznik)))
rok_min <- min(dane_wykresu$rok)
rok_max <- max(dane_wykresu$rok)
zakres_udzialu <- range(wyniki$udzial)        # wszystkie serie i warianty modelu
tytul_udzial <- if (diff(round(100 * zakres_udzialu)) == 0) procent_pl(zakres_udzialu[1]) else
  paste0(liczba_pl(100 * zakres_udzialu[1], 0), "–", procent_pl(zakres_udzialu[2]))
slabnie <- all(wyniki$theta_2_polowa > wyniki$theta_1_polowa)  # θ < 0: bliżej zera = słabszy wpływ

wykres <- ggplot(dane_wykresu, aes(rok)) +
  geom_ribbon(aes(ymin = pmin(pm_zmierzone, pm_bez_ocieplenia), ymax = pmax(pm_zmierzone, pm_bez_ocieplenia),
                  fill = "Wkład ocieplenia"), alpha = 0.55) +
  geom_line(data = linie, aes(y = pm, colour = typ, linetype = typ), linewidth = 0.9) +
  geom_point(data = linie, aes(y = pm, colour = typ), size = 1.9) +
  geom_text(data = konce, aes(x = rok + 0.35, y = pm_etykiety, label = etykieta, colour = typ),
            hjust = 0, size = 3.3, family = FONT, show.legend = FALSE) +
  facet_wrap(~ naglowek, nrow = 1) +
  scale_colour_manual(values = setNames(c(KOLOR_ZMIERZONE, KOLOR_BEZ), c(ZMIERZONE, BEZ)), name = NULL) +
  scale_linetype_manual(values = setNames(c("solid", "22"), c(ZMIERZONE, BEZ)), name = NULL) +
  scale_fill_manual(values = c("Wkład ocieplenia" = KOLOR_WKLAD), name = NULL) +
  scale_x_continuous(breaks = seq(2010, 2030, 5), expand = expansion(mult = c(0.02, 0.26))) +
  scale_y_continuous(labels = function(v) liczba_pl(v, 0), expand = expansion(mult = c(0, 0.05))) +
  expand_limits(y = 0) +
  coord_cartesian(clip = "off") +
  guides(colour = guide_legend(order = 1), linetype = guide_legend(order = 1),
         fill = guide_legend(order = 2)) +
  labs(
    title = sprintf("Ocieplenie klimatu tłumaczy tylko ok. %s spadku zapylenia we Wrocławiu", tytul_udzial),
    subtitle = paste0(
      sprintf(paste0(
        "Średnie roczne stężenie pyłu: zmierzone i w scenariuszu bez ocieplenia – każdy dzień chłodniejszy o przyrost\n",
        "z trendu temperatury %d–%d (%s °C na dekadę) od %d r. Model dzienny: pył ~ temperatura dziś i 7 dni\n",
        "wcześniej + pył z 7 poprzednich dni + trend emisji (M1); M2–M3 dodają sezonowość i osobny efekt ogrzewania."),
        trend$od, trend$do, liczba_pl(trend_dekada, 2, plus = TRUE), min(dane_wykresu$rok)),
      if (slabnie) "\nWpływ temperatury na pył słabnie z czasem (czystsze ogrzewanie), więc to raczej górne oszacowanie." else ""),
    x = NULL, y = "Średnie roczne stężenie [µg/m³]",
    caption = podpis_grafiki("wykres", c(
      sprintf("Źródło danych: GIOŚ - EKOINFONET, lata %d–%d, wybrane stacje, dane przetworzone.", lata_pylu[1], lata_pylu[2]),
      ZRODLO_IMGW))
  ) +
  theme_wrodata(base_size = 11, base_family = FONT) +
  theme(
    panel.spacing.x  = unit(1.4, "lines"),
    panel.grid.minor = element_blank(),
    strip.text       = element_text(face = "bold", size = 10, hjust = 0, lineheight = 1.15),
    legend.key.width = unit(1.2, "cm")
  )

zapisz_wykres(wykres, PLIK_PNG, szerokosc = 11, wysokosc = 6.7)

# ---- Podsumowanie w konsoli ---------------------------------------------------------

cat(sprintf("Ocieplenie (trend %d–%d, średnia z miesięcy): %s °C na dekadę\n\n",
            trend$od, trend$do, liczba_pl(trend_dekada, 2, plus = TRUE)))
for (i in seq_len(nrow(SERIE))) {
  w <- wyniki[wyniki$stacja == SERIE$stacja[i] & wyniki$wskaznik == SERIE$wskaznik[i], ]
  cat(sprintf("%s, %s (%s), lata %d–%d\n", nazwa_stacji(w$stacja[1]), wskaznik_pl(w$wskaznik[1]),
              w$stacja[1], w$lata_od[1], w$lata_do[1]))
  cat(sprintf("  trend zmierzonych średnich rocznych: %s µg/m³ w całym okresie; ocieplenie w tym czasie %s °C\n",
              liczba_pl(w$zmiana_pm[1], 1, plus = TRUE), liczba_pl(w$ocieplenie_C[1], 2, plus = TRUE)))
  cat(sprintf("  %-4s %7s %22s %22s %15s %7s %13s %20s\n", "", "R²", "θ [µg/m³/°C]", "θ sezon grzewczy",
              sprintf("θ ≤%d | >%d", w$polowa_do_roku[1], w$polowa_do_roku[1]), "dni", "wkład ociepl.",
              "udział (95% CI)"))
  for (j in seq_len(nrow(w))) {
    cat(sprintf("  %-4s %7s %22s %22s %15s %7d %13s %20s\n", w$model[j], liczba_pl(w$r2[j], 3),
                sprintf("%s [%s; %s]", liczba_pl(w$theta_ug_na_C[j], 2), liczba_pl(w$theta_dolny[j], 2),
                        liczba_pl(w$theta_gorny[j], 2)),
                if (w$model[j] == "M3") sprintf("%s [%s; %s]", liczba_pl(w$theta_grzewczy[j], 2),
                                                 liczba_pl(w$theta_grzewczy_dolny[j], 2),
                                                 liczba_pl(w$theta_grzewczy_gorny[j], 2)) else "–",
                paste(liczba_pl(w$theta_1_polowa[j], 2), "|", liczba_pl(w$theta_2_polowa[j], 2)),
                w$dni_w_modelu[j], liczba_pl(w$wklad_ocieplenia[j], 2, plus = TRUE),
                sprintf("%s [%s; %s]", procent_pl(w$udzial[j], 1), procent_pl(w$udzial_dolny[j], 1),
                        procent_pl(w$udzial_gorny[j], 1))))
  }
  cat("\n")
}
cat("Zapisano:\n ", PLIK_PNG, "\n ", PLIK_UDZIAL, "\n ", PLIK_WSP, "\n ", PLIK_ROCZNE, "\n")
