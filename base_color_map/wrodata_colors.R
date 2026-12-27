# =============================================================================
#  WroData – bazowa mapa kolorów (base_color_map)
# =============================================================================
#
#  Palety odtworzone z grafik opublikowanych w postach WroData
#  (folder: Historia/.../posts/media/analizy, 84 grafiki).
#
#  Co wynika z analizy postów (wartości uzgodnione z motywami THEME/blankbg
#  z wcześniejszych analiz):
#    * tło ZAWSZE szare  #DEDFE1  (jednolite – panel i całe płótno,
#      także na mapach),
#    * biała siatka (główna i pomocnicza), brak znaczników osi,
#    * tytuły, podtytuły, podpis i tekst w ciepłym grafitowym  #4E4D47,
#      tytuł pogrubiony, podtytuł kursywą, podpis wyrównany do prawej,
#      czcionka Ubuntu,
#    * kolory danych z rodziny ColorBrewer YlOrBr / Oranges:
#      #993404, #D95F0E, #FE9929, #FEC44F, #FED98E, #722603, #CC4405,
#    * szarości dla kategorii „pozostałe / absencja” (#808080, #B3B3B3),
#    * okazjonalnie chłodne akcenty: granat #08519C, błękit #8EB9D9.
#
#  Użycie:
#    source("C:/Krzysiek/wrodata/base_color_map/wrodata_colors.R")
#
#    wd_paleta(4)                       # 4 kolory kategoryczne
#    wd_paleta(6, "sekwencyjna")        # 6 odcieni od jasnego do ciemnego
#    wd_skala()(100)                    # skala ciągła -> 100 kolorów
#
#    ggplot(df, aes(x, y, fill = grupa)) +
#      geom_col() +
#      scale_fill_wd_d() +
#      labs(title = "...", caption = wd_podpis("GUS")) +
#      theme_wrodata()
#
#    ggplot(gminy) + geom_sf(aes(fill = wartosc)) +   # mapy
#      scale_fill_wd_c() + theme_wrodata_mapa()
#
#  Moduł nie ma twardych zależności: palety działają w czystym R
#  (grDevices). Funkcje scale_*_wd_*() i theme_wrodata*() wymagają ggplot2.
# =============================================================================


# ---- 1. Kolory nazwane -------------------------------------------------------

wd_kolory <- c(
  # tło
  tlo          = "#DEDFE1",  # tło wykresów i map – zawsze szare
  siatka       = "#FFFFFF",
  pasek_facet  = "#D9D9D9",

  # typografia
  tytul        = "#4E4D47",  # tytuł, podtytuł, podpis (TEXT_COL)
  tekst        = "#4E4D47",  # osie, legenda, etykiety

  # rodzina pomarańczowo-brązowa (od najciemniejszego)
  czekolada   = "#3D1A08",
  braz        = "#722603",  # = C3
  rdza        = "#993404",  # = C4
  cegla       = "#CC4405",  # = C5
  pomarancz   = "#D95F0E",  # kolor sygnaturowy: pojedyncza seria, wyróżnienie
  mandarynka  = "#FE9929",
  zloty       = "#FEC44F",
  piasek      = "#FED98E",

  # ziemiste i neutralne
  orzech      = "#7A5C45",
  bez         = "#E4D6A7",
  grafit      = "#4E4D47",
  szary       = "#808080",
  szary_jasny = "#999999",
  brak_danych = "#B3B3B3",

  # chłodne akcenty (używane historycznie, np. wykresy Straży Miejskiej)
  granat      = "#08519C",
  blekit      = "#8EB9D9"
)

# Rampa odcieni z wcześniejszych analiz (C11 najjaśniejszy … C0 czarny).
# Nazwy zgodne ze starym kodem: wd_odcienie[["C4"]] == "#993404".
wd_odcienie <- c(
  C11 = "#FEEEE6", C10 = "#FDCFB9", C9 = "#FCB08D", C8 = "#FB9160",
  C7  = "#FA7233", C6  = "#F95306", C5 = "#CC4405", C4 = "#993404",
  C3  = "#722603", C2  = "#461702", C1 = "#190801", C0 = "#000000"
)

# Czcionka używana w motywach WroData.
wd_czcionka <- "Ubuntu"


# ---- 2. Palety dyskretne (2–10 kolorów) --------------------------------------
#
#  kategoryczna – dla kategorii BEZ porządku (miasta, partie, typy).
#      Dobrane osobno dla każdego n tak, by zmaksymalizować minimalną
#      różnicę barw ΔE2000 (także w symulacji deuteranopii i protanopii)
#      przy zachowaniu stylu: zawsze zawiera pomarańcz #D95F0E, maks.
#      2 szarości, chłodne akcenty dopiero od 7 kolorów.
#        n = 2–5  : min ΔE ≥ 24
#        n = 6–7  : min ΔE ≥ 18,5
#        n = 8–10 : min ΔE ≥ 15
#
#  sekwencyjna – dla danych UPORZĄDKOWANYCH (przedziały, lata, rangi),
#      od jasnego złota do ciemnej czekolady; równe kroki percepcyjne.
#      Najjaśniejszy kolor wciąż odcina się od szarego tła (ΔE ≥ 23).
#
#  rozbiezna – dla odchyleń od wartości środkowej (np. zmiana r/r):
#      granat ← błękit ← ciepła biel → złoto → pomarańcz → brąz.

wd_palety <- list(

  kategoryczna = list(
    `2`  = c("#722603", "#D95F0E"),
    `3`  = c("#722603", "#D95F0E", "#FEC44F"),
    `4`  = c("#722603", "#D95F0E", "#FEC44F", "#808080"),
    `5`  = c("#722603", "#D95F0E", "#FEC44F", "#4E4D47", "#999999"),
    `6`  = c("#3D1A08", "#993404", "#D95F0E", "#FEC44F", "#4E4D47", "#999999"),
    `7`  = c("#3D1A08", "#993404", "#D95F0E", "#FEC44F", "#4E4D47", "#999999",
             "#08519C"),
    `8`  = c("#3D1A08", "#993404", "#D95F0E", "#FEC44F", "#4E4D47", "#999999",
             "#08519C", "#8EB9D9"),
    `9`  = c("#3D1A08", "#993404", "#D95F0E", "#FEC44F", "#7A5C45", "#4E4D47",
             "#999999", "#08519C", "#8EB9D9"),
    `10` = c("#3D1A08", "#993404", "#D95F0E", "#FEC44F", "#7A5C45", "#E4D6A7",
             "#4E4D47", "#999999", "#08519C", "#8EB9D9")
  ),

  sekwencyjna = list(
    `2`  = c("#FEC44F", "#532007"),
    `3`  = c("#FFCA5D", "#D95F0E", "#501F08"),
    `4`  = c("#FFCE65", "#F4831E", "#B34003", "#4D1F08"),
    `5`  = c("#FFD26D", "#FE9929", "#D95F0E", "#993404", "#4A1E08"),
    `6`  = c("#FFD575", "#FFA837", "#EF7617", "#CC4405", "#882F05", "#481D08"),
    `7`  = c("#FFD97C", "#FFB340", "#F78921", "#D95F0E", "#B34003", "#7B2B06",
             "#451C08"),
    `8`  = c("#FFDC83", "#FEBB47", "#FE9929", "#EC7115", "#CC4405", "#A33904",
             "#722603", "#3D1A08"),
    `9`  = c("#FEE391", "#FEC44F", "#FEA333", "#F4811D", "#D95F0E", "#BF4603",
             "#993404", "#682606", "#3D1A08"),
    `10` = c("#FEE391", "#FEC44F", "#FFAD3B", "#FA8F24", "#EB6F14", "#D25305",
             "#B24003", "#8A3005", "#612407", "#3D1A08")
  ),

  rozbiezna = list(
    `2`  = c("#1A4A86", "#E3791F"),
    `3`  = c("#194783", "#F6F3EC", "#993404"),
    `4`  = c("#174480", "#9EC2DD", "#FFCC6A", "#993404"),
    `5`  = c("#15427D", "#719EC8", "#F6F3EC", "#F2A138", "#993404"),
    `6`  = c("#133F7A", "#4A7EB3", "#9EC2DD", "#FFCC6A", "#E1741C", "#893308"),
    `7`  = c("#113C77", "#467BB2", "#8EB9D9", "#F6F3EC", "#FEC44F", "#E07019",
             "#853008"),
    `8`  = c("#0F3974", "#2967A3", "#6291C0", "#9EC2DD", "#FFCC6A", "#EC902E",
             "#C8560D", "#802E08"),
    `9`  = c("#0D3671", "#2A69A5", "#6A98C4", "#B3CEE3", "#F6F3EC", "#FED98E",
             "#EF9934", "#CB580D", "#722603"),
    `10` = c("#0B336E", "#225894", "#4379B0", "#6E9BC6", "#9EC2DD", "#FFCC6A",
             "#F19D36", "#DE6C17", "#B1490B", "#722603"),
    `11` = c("#08306B", "#235B97", "#4E81B5", "#80ACD1", "#C2D7E7", "#F6F3EC",
             "#FEDEA5", "#F8B243", "#E3791F", "#B64B0C", "#722603")
  )
)


# ---- 3. Skale ciągłe ---------------------------------------------------------
#  Węzły rozmieszczone w równych odstępach percepcyjnych (ΔE2000);
#  interpolacja w przestrzeni Lab daje płynną, równomierną skalę.

wd_skale_ciagle <- list(
  sekwencyjna = c("#FEE391", "#FEC44F", "#FEA635", "#F4831E", "#D95F0E",
                  "#BF4603", "#993404", "#662506", "#3D1A08"),
  rozbiezna   = c("#08306B", "#235B97", "#4E81B5", "#80ACD1", "#C2D7E7",
                  "#F6F3EC",
                  "#FEDEA5", "#F8B243", "#E3791F", "#B64B0C", "#722603")
)


# ---- 4. Funkcje dostępu do palet ---------------------------------------------

# Rozpoznaje nazwę typu palety (polskie nazwy + angielskie aliasy).
.wd_typ <- function(typ) {
  aliasy <- c(
    kategoryczna = "kategoryczna", kat = "kategoryczna", cat = "kategoryczna",
    qual = "kategoryczna", qualitative = "kategoryczna",
    sekwencyjna  = "sekwencyjna",  sek = "sekwencyjna",  seq = "sekwencyjna",
    sequential = "sekwencyjna",
    rozbiezna    = "rozbiezna",    roz = "rozbiezna",    div = "rozbiezna",
    diverging = "rozbiezna"
  )
  t <- tolower(as.character(typ)[1])
  if (is.na(t) || !t %in% names(aliasy)) {
    stop("Nieznany typ palety: '", typ, "'. Dostępne: 'kategoryczna', ",
         "'sekwencyjna', 'rozbiezna' (lub 'cat', 'seq', 'div').", call. = FALSE)
  }
  unname(aliasy[t])
}

#' Skala ciągła jako funkcja generująca n kolorów.
#'
#' @param typ    "sekwencyjna" (domyślnie) lub "rozbiezna"
#' @param odwroc TRUE = odwrócona kolejność (ciemne -> jasne)
#' @return funkcja function(n) zwracająca wektor n kolorów hex
#' @examples wd_skala()(50); wd_skala("rozbiezna")(9)
wd_skala <- function(typ = "sekwencyjna", odwroc = FALSE) {
  typ <- .wd_typ(typ)
  if (typ == "kategoryczna") {
    stop("Skala ciągła jest dostępna dla typów 'sekwencyjna' i 'rozbiezna'.",
         call. = FALSE)
  }
  kol <- wd_skale_ciagle[[typ]]
  if (isTRUE(odwroc)) kol <- rev(kol)
  grDevices::colorRampPalette(kol, space = "Lab")
}

#' n kolorów pobranych równomiernie ze skali ciągłej.
wd_gradient <- function(n, typ = "sekwencyjna", odwroc = FALSE) {
  wd_skala(typ, odwroc)(n)
}

#' Paleta n kolorów.
#'
#' @param n      liczba kolorów (kategoryczna: 1–10; sekwencyjna i
#'               rozbiezna: dowolna – powyżej 10/11 interpolowana ze skali
#'               ciągłej)
#' @param typ    "kategoryczna" (domyślnie), "sekwencyjna" lub "rozbiezna"
#' @param odwroc TRUE = odwrócona kolejność
#' @return wektor kolorów hex
#' @examples wd_paleta(3); wd_paleta(7, "seq"); wd_paleta(5, "div", odwroc = TRUE)
wd_paleta <- function(n, typ = "kategoryczna", odwroc = FALSE) {
  typ <- .wd_typ(typ)
  n <- suppressWarnings(as.integer(n))
  if (length(n) != 1L || is.na(n) || n < 1L) {
    stop("`n` musi być dodatnią liczbą całkowitą.", call. = FALSE)
  }
  klucz <- as.character(n)

  if (n == 1L) {
    kol <- if (typ == "rozbiezna") wd_skale_ciagle$rozbiezna[6] else wd_kolory[["pomarancz"]]
  } else if (klucz %in% names(wd_palety[[typ]])) {
    kol <- wd_palety[[typ]][[klucz]]
  } else if (typ == "kategoryczna") {
    stop("Paleta kategoryczna ma maksymalnie 10 kolorów (potrzeba ", n, "). ",
         "Zgrupuj mniejsze kategorie jako 'Pozostałe' (wd_kolory[['szary']]) ",
         "albo – jeśli kategorie mają porządek – użyj typ = 'sekwencyjna'.",
         call. = FALSE)
  } else {
    kol <- wd_gradient(n, typ)
  }

  if (isTRUE(odwroc)) kol <- rev(kol)
  unname(kol)
}

#' Kolory do wyróżnienia wybranych kategorii (reszta na szaro).
#' Typowy zabieg z postów: Wrocław na pomarańczowo, inne miasta szare.
#'
#' @param poziomy  wektor kategorii (np. df$miasto lub levels(df$miasto))
#' @param wyroznij kategorie do wyróżnienia
#' @param kolor    kolor (lub kolory – po jednym na wyróżnioną kategorię)
#' @param reszta   kolor pozostałych kategorii
#' @return nazwany wektor – gotowy do scale_fill_manual(values = ...)
#' @examples wd_wyroznienie(c("Kraków", "Wrocław", "Poznań"), "Wrocław")
wd_wyroznienie <- function(poziomy, wyroznij,
                           kolor  = wd_kolory[["pomarancz"]],
                           reszta = wd_kolory[["szary_jasny"]]) {
  poziomy <- if (is.factor(poziomy)) levels(poziomy) else unique(as.character(poziomy))
  kol <- rep(unname(reszta), length(poziomy))
  names(kol) <- poziomy
  kolor <- rep_len(unname(kolor), length(wyroznij))
  idx <- match(wyroznij, poziomy)
  kol[idx[!is.na(idx)]] <- kolor[!is.na(idx)]
  kol
}

#' Standardowy podpis wykresu WroData.
#' @examples wd_podpis("PKW")  # "Autor: WroData (Krzysztof Karabon) | Dane: PKW"
wd_podpis <- function(dane = NULL, autor = "WroData (Krzysztof Karabon)") {
  x <- paste0("Autor: ", autor)
  if (!is.null(dane) && nzchar(dane)) x <- paste0(x, " | Dane: ", dane)
  x
}


# ---- 5. ggplot2: skale -------------------------------------------------------

.wd_wymagaj_ggplot2 <- function() {
  if (!requireNamespace("ggplot2", quietly = TRUE)) {
    stop("Ta funkcja wymaga pakietu ggplot2: install.packages('ggplot2').",
         call. = FALSE)
  }
}

# discrete_scale() zmieniło sygnaturę w ggplot2 3.5 (scale_name wycofane).
.wd_discrete_scale <- function(aesthetics, palette, ...) {
  if (utils::packageVersion("ggplot2") < "3.5.0") {
    ggplot2::discrete_scale(aesthetics, "wd", palette, ...)
  } else {
    ggplot2::discrete_scale(aesthetics = aesthetics, palette = palette, ...)
  }
}

# Przeskalowanie wokół punktu środkowego (dla skal rozbieżnych).
.wd_rescaler_srodek <- function(srodek) {
  function(x, to = c(0, 1), from = range(x, na.rm = TRUE)) {
    scales::rescale_mid(x, to = to, from = from, mid = srodek)
  }
}

#' Dyskretna skala wypełnienia / koloru WroData.
#'
#' @param typ    "kategoryczna" (domyślnie), "sekwencyjna" lub "rozbiezna"
#' @param odwroc TRUE = odwrócona kolejność kolorów
#' @param ...    przekazywane do ggplot2::discrete_scale() (name, labels, ...)
scale_fill_wd_d <- function(typ = "kategoryczna", odwroc = FALSE, ...,
                            aesthetics = "fill") {
  .wd_wymagaj_ggplot2()
  typ <- .wd_typ(typ)
  .wd_discrete_scale(aesthetics = aesthetics,
                     palette = function(n) wd_paleta(n, typ, odwroc),
                     na.value = wd_kolory[["brak_danych"]], ...)
}

scale_colour_wd_d <- function(typ = "kategoryczna", odwroc = FALSE, ...,
                              aesthetics = "colour") {
  scale_fill_wd_d(typ = typ, odwroc = odwroc, ..., aesthetics = aesthetics)
}
scale_color_wd_d <- scale_colour_wd_d

#' Ciągła skala wypełnienia / koloru WroData.
#'
#' @param typ    "sekwencyjna" (domyślnie) lub "rozbiezna"
#' @param odwroc TRUE = odwrócona kolejność
#' @param srodek wartość środkowa dla skali rozbieżnej (domyślnie 0)
#' @param ...    przekazywane do ggplot2::scale_fill_gradientn()
scale_fill_wd_c <- function(typ = "sekwencyjna", odwroc = FALSE, srodek = 0, ...,
                            aesthetics = "fill") {
  .wd_wymagaj_ggplot2()
  typ <- .wd_typ(typ)
  args <- list(colours = wd_skala(typ, odwroc)(256),
               na.value = wd_kolory[["brak_danych"]],
               aesthetics = aesthetics, ...)
  if (typ == "rozbiezna") args$rescaler <- .wd_rescaler_srodek(srodek)
  do.call(ggplot2::scale_fill_gradientn, args)
}

scale_colour_wd_c <- function(typ = "sekwencyjna", odwroc = FALSE, srodek = 0, ...,
                              aesthetics = "colour") {
  scale_fill_wd_c(typ = typ, odwroc = odwroc, srodek = srodek, ...,
                  aesthetics = aesthetics)
}
scale_color_wd_c <- scale_colour_wd_c

#' Skala przedziałowa (binned) – np. kartogramy z legendą w przedziałach.
#' @param ... przekazywane do ggplot2::scale_fill_stepsn() (breaks, n.breaks, ...)
scale_fill_wd_b <- function(typ = "sekwencyjna", odwroc = FALSE, srodek = 0, ...,
                            aesthetics = "fill") {
  .wd_wymagaj_ggplot2()
  typ <- .wd_typ(typ)
  args <- list(colours = wd_skala(typ, odwroc)(256),
               na.value = wd_kolory[["brak_danych"]],
               aesthetics = aesthetics, ...)
  if (typ == "rozbiezna") args$rescaler <- .wd_rescaler_srodek(srodek)
  do.call(ggplot2::scale_fill_stepsn, args)
}

scale_colour_wd_b <- function(typ = "sekwencyjna", odwroc = FALSE, srodek = 0, ...,
                              aesthetics = "colour") {
  scale_fill_wd_b(typ = typ, odwroc = odwroc, srodek = srodek, ...,
                  aesthetics = aesthetics)
}
scale_color_wd_b <- scale_colour_wd_b


# ---- 6. ggplot2: motywy ------------------------------------------------------

# Zwraca "Ubuntu", jeśli czcionka jest zainstalowana (wg systemfonts),
# w przeciwnym razie "" (domyślna czcionka urządzenia – bez ostrzeżeń).
wd_rodzina_czcionki <- function() {
  ok <- tryCatch(
    requireNamespace("systemfonts", quietly = TRUE) &&
      wd_czcionka %in% systemfonts::system_fonts()$family,
    error = function(e) FALSE
  )
  if (isTRUE(ok)) wd_czcionka else ""
}

#' Motyw WroData: szare tło #DEDFE1, biała siatka, grafitowe tytuły i tekst.
#' Rozmiary jak w motywie THEME z wcześniejszych analiz:
#' tytuł = base_size + 2 (pogrubiony), podtytuł = base_size (kursywa),
#' osie i legenda = base_size, podpis = base_size - 2.
#'
#' @param base_size   bazowy rozmiar czcionki (domyślnie 12)
#' @param base_family rodzina czcionki (domyślnie Ubuntu, jeśli zainstalowana)
#' @param palety      TRUE = w ggplot2 >= 4.0 domyślne palety (gdy nie dodano
#'                    scale_*) i domyślny kolor geometrii stają się WroData
theme_wrodata <- function(base_size = 12, base_family = wd_rodzina_czcionki(),
                          palety = TRUE) {
  .wd_wymagaj_ggplot2()
  tlo   <- wd_kolory[["tlo"]]
  tekst <- wd_kolory[["tekst"]]
  tytul <- wd_kolory[["tytul"]]
  et <- ggplot2::element_text
  el <- ggplot2::element_line
  er <- ggplot2::element_rect
  eb <- ggplot2::element_blank
  m  <- ggplot2::margin
  u  <- ggplot2::unit

  th <- ggplot2::theme_grey(base_size = base_size, base_family = base_family) +
    ggplot2::theme(
      text              = et(family = base_family, size = base_size - 2,
                             colour = tekst),
      plot.background   = er(fill = tlo, colour = NA),
      panel.background  = er(fill = tlo, colour = NA),
      panel.border      = eb(),
      panel.grid.major  = el(colour = wd_kolory[["siatka"]], linewidth = 0.6),
      panel.grid.minor  = el(colour = wd_kolory[["siatka"]], linewidth = 0.3),
      axis.line         = eb(),
      axis.ticks        = eb(),
      axis.text         = et(size = base_size, colour = tekst),
      axis.text.x       = et(hjust = 0.5),
      axis.title        = et(size = base_size, colour = tekst),
      plot.title        = et(size = base_size + 2, face = "bold", hjust = 0,
                             colour = tytul, margin = m(b = 4)),
      plot.subtitle     = et(size = base_size, face = "italic", hjust = 0,
                             colour = tytul, margin = m(b = 10)),
      plot.caption      = et(size = base_size - 2, hjust = 1, lineheight = 1.1,
                             colour = tytul, margin = m(t = 10)),
      plot.title.position   = "plot",
      plot.caption.position = "plot",
      legend.position   = "bottom",
      legend.direction  = "horizontal",
      legend.key.width  = u(0.9, "cm"),
      legend.key.height = u(0.3, "cm"),
      legend.background = er(fill = tlo, colour = NA),
      legend.key        = er(fill = tlo, colour = NA),
      legend.text       = et(size = base_size, hjust = 0, colour = tekst),
      legend.title      = et(size = base_size, hjust = 0, colour = tekst),
      strip.background  = er(fill = wd_kolory[["pasek_facet"]], colour = NA),
      strip.text        = et(size = base_size, colour = tekst,
                             margin = m(4, 4, 4, 4)),
      plot.margin       = m(12, 16, 8, 10)
    )

  if (isTRUE(palety)) {
    th <- .wd_domyslne_palety(th, wypelnienie = wd_kolory[["pomarancz"]])
  }
  th
}

# ggplot2 >= 4.0: domyślne kolory geometrii i palety ustawiane w motywie.
# `wypelnienie` = domyślne wypełnienie słupków/obszarów (NULL = bez zmian).
.wd_domyslne_palety <- function(th, wypelnienie = NULL) {
  if (utils::packageVersion("ggplot2") < "4.0.0") return(th)
  th <- tryCatch({
    geom <- if (is.null(wypelnienie)) {
      ggplot2::element_geom(ink = wd_kolory[["tekst"]], paper = wd_kolory[["tlo"]],
                            accent = wd_kolory[["pomarancz"]])
    } else {
      ggplot2::element_geom(ink = wd_kolory[["tekst"]], paper = wd_kolory[["tlo"]],
                            accent = wd_kolory[["pomarancz"]],
                            fill = wypelnienie)
    }
    th + ggplot2::theme(geom = geom)
  }, error = function(e) th)
  # domyślne palety, gdy na wykresie nie dodano scale_*_wd_*()
  tryCatch({
    pal_ciagla <- scales::pal_gradient_n(wd_skala("sekwencyjna")(256))
    pal_dyskr  <- function(n) wd_paleta(n)
    th + ggplot2::theme(
      palette.fill.discrete     = pal_dyskr,
      palette.colour.discrete   = pal_dyskr,
      palette.fill.continuous   = pal_ciagla,
      palette.colour.continuous = pal_ciagla
    )
  }, error = function(e) th)
}

#' Motyw mapowy WroData (układ jak blankbg z wcześniejszych analiz, ale na
#' szarym tle #DEDFE1): bez osi i siatki, legenda na dole bez tytułu,
#' tytuły i tekst #4E4D47, czcionka Ubuntu.
#' Rozmiary jak w blankbg przy base_size = 10: tytuł 16, podtytuł 8
#' (kursywa), podpis 6, legenda 10 – skalują się proporcjonalnie.
#'
#' @param base_size     bazowy rozmiar tekstu (domyślnie 10)
#' @param base_family   rodzina czcionki (domyślnie Ubuntu, jeśli zainstalowana)
#' @param tytul_legendy TRUE = pokaż tytuł legendy (w blankbg ukryty)
#' @param palety        TRUE = w ggplot2 >= 4.0 domyślne palety WroData
#' @examples
#'   ggplot(gminy) + geom_sf(aes(fill = wartosc), colour = "white") +
#'     scale_fill_wd_c() + theme_wrodata_mapa()
theme_wrodata_mapa <- function(base_size = 10, base_family = wd_rodzina_czcionki(),
                               tytul_legendy = FALSE, palety = TRUE) {
  .wd_wymagaj_ggplot2()
  tlo   <- wd_kolory[["tlo"]]
  tekst <- wd_kolory[["tekst"]]
  tytul <- wd_kolory[["tytul"]]
  et <- ggplot2::element_text
  er <- ggplot2::element_rect
  eb <- ggplot2::element_blank
  m  <- ggplot2::margin
  u  <- ggplot2::unit
  k  <- base_size / 10   # skala względem blankbg (10 / 16 / 8 / 6)

  th <- ggplot2::theme_void(base_size = base_size, base_family = base_family) +
    ggplot2::theme(
      axis.line         = eb(),
      axis.text         = eb(),
      axis.ticks        = eb(),
      axis.title        = eb(),
      panel.border      = eb(),
      panel.grid.major  = eb(),
      panel.grid.minor  = eb(),
      plot.background   = er(fill = tlo, colour = NA),
      panel.background  = er(fill = tlo, colour = NA),
      text              = et(family = base_family, size = base_size,
                             colour = tekst),
      legend.position   = "bottom",
      legend.key.width  = u(1, "cm"),
      legend.title      = if (isTRUE(tytul_legendy))
                            et(size = base_size, hjust = 0, colour = tekst)
                          else eb(),
      legend.background = er(fill = tlo, colour = NA),
      legend.key        = er(fill = tlo, colour = NA),
      legend.text       = et(family = base_family, size = base_size, hjust = 0,
                             colour = tekst),
      # hjust 0 / 1: kazdy wiersz od tej samej krawedzi (0.01 / 0.99 przesuwa
      # wiersz o 1% jego dlugosci, wiec wiersze roznej dlugosci sie rozjezdzaja)
      plot.title        = et(family = base_family, size = 16 * k, hjust = 0,
                             colour = tytul, margin = m(b = 4)),
      plot.subtitle     = et(family = base_family, size = 8 * k, hjust = 0,
                             face = "italic", colour = tytul, margin = m(b = 6)),
      plot.caption      = et(family = base_family, size = 6 * k, hjust = 1,
                             colour = tytul, margin = m(t = 6)),
      strip.text        = et(size = base_size, colour = tekst,
                             margin = m(4, 4, 4, 4)),
      plot.margin       = m(10, 10, 6, 10)
    )

  if (isTRUE(palety)) th <- .wd_domyslne_palety(th)
  th
}


# ---- 7. Podgląd palet --------------------------------------------------------

#' Rysuje wszystkie palety na tle WroData (grafika bazowa R).
#' @param typ wektor typów do pokazania
#' @examples wd_pokaz(); wd_pokaz("sekwencyjna")
wd_pokaz <- function(typ = c("kategoryczna", "sekwencyjna", "rozbiezna")) {
  typ <- vapply(typ, .wd_typ, character(1))
  wiersze <- list()
  for (t in typ) {
    wiersze[[length(wiersze) + 1]] <- list(etykieta = toupper(t), kol = NULL)
    for (k in names(wd_palety[[t]])) {
      wiersze[[length(wiersze) + 1]] <- list(etykieta = paste0("n = ", k),
                                             kol = wd_palety[[t]][[k]])
    }
    if (t != "kategoryczna") {
      wiersze[[length(wiersze) + 1]] <- list(etykieta = "ciągła",
                                             kol = wd_skala(t)(200))
    }
  }
  stare <- graphics::par(bg = wd_kolory[["tlo"]], mar = c(0.5, 0.5, 0.5, 0.5))
  on.exit(graphics::par(stare))
  nw <- length(wiersze)
  graphics::plot.new()
  graphics::plot.window(xlim = c(0, 1), ylim = c(nw, 0))
  for (i in seq_along(wiersze)) {
    w <- wiersze[[i]]
    if (is.null(w$kol)) {
      graphics::text(0, i - 0.5, w$etykieta, adj = c(0, 0.5), font = 2,
                     col = wd_kolory[["tekst"]], cex = 0.8)
      next
    }
    graphics::text(0.1, i - 0.5, w$etykieta, adj = c(1, 0.5),
                   col = wd_kolory[["tekst"]], cex = 0.7)
    n <- length(w$kol)
    x <- seq(0.12, 1, length.out = n + 1)
    graphics::rect(x[-(n + 1)], i - 0.9, x[-1], i - 0.1, col = w$kol,
                   border = if (n > 20) NA else wd_kolory[["tlo"]])
  }
  invisible(NULL)
}
