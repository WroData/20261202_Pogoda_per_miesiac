# =============================================================================
#  Model pyłu i ocieplenia – obliczenia (bez czytania plików i rysowania)
# =============================================================================
#
#  Opis metody: nagłówek model_pm_ocieplenie.R. Wymaga wspolne.R.
# =============================================================================

LAGI                  <- 7
KLIMAT_OD             <- 1981          # początek okresu, z którego liczymy trend ocieplenia
SEZON_GRZEWCZY        <- c(10:12, 1:4)
LOSOWANIA             <- 2000
ROZBIEG               <- 365           # dni przed serią, żeby filtr opóźnień PM zdążył się ustalić
MIN_POKRYCIE_ROKU     <- 0.85          # rok wchodzi do trendu, gdy ma ≥85% dni z pomiarem
MIN_POKRYCIE_MIESIACA <- 0.50          # … i każdy miesiąc ≥50% dni (bez „dziurawych” zim)

ZM_TSR     <- c("tsr", paste0("tsr_lag", 1:LAGI))
ZM_TSR_GRZ <- paste0(ZM_TSR, "_grz")
ZM_PM      <- paste0("pm_lag", 1:LAGI)

MODELE <- list(
  M1 = list(opis = "M1: tsr, opóźnienia tsr i PM, trend emisji",
            zmienne = c(ZM_TSR, ZM_PM, "czas")),
  M2 = list(opis = "M2: M1 + efekty miesięcy",
            zmienne = c(ZM_TSR, ZM_PM, "czas", "miesiac")),
  M3 = list(opis = "M3: M2 + osobny wpływ temperatury w sezonie grzewczym",
            zmienne = c(ZM_TSR, ZM_TSR_GRZ, ZM_PM, "czas", "miesiac"))
)

# ---- Ocieplenie: trend temperatury każdego miesiąca ------------------------------

# Nachylenie prostej MNK i jego błąd standardowy.
nachylenie <- function(y, x) sum((x - mean(x)) * y) / sum((x - mean(x))^2)
blad_nachylenia <- function(y, x) {
  reszty <- y - mean(y) - nachylenie(y, x) * (x - mean(x))
  sqrt(sum(reszty^2) / (length(x) - 2) / sum((x - mean(x))^2))
}

# Trend średniej temperatury każdego miesiąca [°C/rok] od roku `od` do ostatniego pełnego roku
# oraz błąd względny trendu średniej rocznej (jeden dla wszystkich miesięcy).
trend_ocieplenia <- function(temp, od = KLIMAT_OD) {
  m <- srednie_miesieczne(temp)
  if (min(m$rok) > od) {
    stop("Temperatury zaczynają się w ", min(m$rok), " r., a trend ocieplenia liczymy od ", od,
         " r. – pobierz pełny zakres: py src/pobierz_imgw_dzienne.py", call. = FALSE)
  }
  pelne_lata <- with(aggregate(pelny ~ rok, m, sum), rok[pelny == 12 & rok >= od])
  do <- max(pelne_lata)
  m <- m[m$pelny & m$rok >= od & m$rok <= do, ]
  roczne <- vapply(pelne_lata, function(r) mean(m$tsr[m$rok == r]), numeric(1))
  list(od = od, do = do,
       na_rok = vapply(1:12, function(k) nachylenie(m$tsr[m$mies == k], m$rok[m$mies == k]), numeric(1)),
       blad_wzgledny = blad_nachylenia(roczne, pelne_lata) / abs(nachylenie(roczne, pelne_lata)))
}

rok_dziesietny <- function(data) rok_z(data) + (as.numeric(format(data, "%j")) - 0.5) / dni_w_roku(rok_z(data))

# Przyrost temperatury z trendu względem chwili t0 (dla każdego dnia osobno wg miesiąca).
przyrost_temperatury <- function(daty, t0, trend_na_rok) trend_na_rok[mies_z(daty)] * (rok_dziesietny(daty) - t0)

# ---- Przygotowanie serii -----------------------------------------------------------

przesun <- function(x, k) c(rep(NA, k), head(x, -k))

# seria: data, pm; temp: data, tsr. Dzień po dniu, z opóźnieniami i sezonem grzewczym.
przygotuj_dane <- function(seria, temp) {
  d <- data.frame(data = seq(min(seria$data) - ROZBIEG, min(max(seria$data), max(temp$data)), by = "day"))
  d <- merge(d, seria[, c("data", "pm")], all.x = TRUE)
  d <- merge(d, temp[, c("data", "tsr")], all.x = TRUE)
  d <- d[order(d$data), ]
  for (k in 1:LAGI) {
    d[[paste0("tsr_lag", k)]] <- przesun(d$tsr, k)
    d[[paste0("pm_lag", k)]]  <- przesun(d$pm, k)
  }
  d$rok      <- rok_z(d$data)
  d$czas     <- rok_dziesietny(d$data) - mean(d$rok)
  d$miesiac  <- factor(mies_z(d$data), levels = 1:12)
  d$grzewczy <- as.integer(d$miesiac %in% SEZON_GRZEWCZY)
  for (z in ZM_TSR) d[[paste0(z, "_grz")]] <- d[[z]] * d$grzewczy
  d
}

# Lata z pomiarem w ≥85% dni i z każdym miesiącem pokrytym co najmniej w połowie.
lata_z_pokryciem <- function(daty_pomiarow) {
  ile  <- table(rok_z(daty_pomiarow), factor(mies_z(daty_pomiarow), levels = 1:12))
  lata <- as.integer(rownames(ile))
  dni  <- outer(lata, 1:12, dni_w_miesiacu)
  lata[rowSums(ile) / rowSums(dni) >= MIN_POKRYCIE_ROKU & rowSums(ile / dni >= MIN_POKRYCIE_MIESIACA) == 12]
}

# ---- Narzędzia modelu ----------------------------------------------------------------

dopasuj <- function(zmienne, d) lm(reformulate(zmienne, "pm"), data = d)

# Macierz kowariancji Newey-West (jądro Bartletta, automatyczna liczba opóźnień).
vcov_hac <- function(model) {
  X <- model.matrix(model)
  u <- X * residuals(model)
  n <- nrow(X)
  L <- floor(4 * (n / 100)^(2 / 9))
  S <- crossprod(u)
  for (l in seq_len(L)) {
    G <- crossprod(u[(l + 1):n, , drop = FALSE], u[1:(n - l), , drop = FALSE])
    S <- S + (1 - l / (L + 1)) * (G + t(G))
  }
  chleb <- solve(crossprod(X))
  V <- chleb %*% S %*% chleb * n / (n - ncol(X))
  dimnames(V) <- list(colnames(X), colnames(X))
  V
}

# θ = Σ b / (1 − Σ f); z_grz = TRUE: efekt w sezonie grzewczym (M3).
theta <- function(b, z_grz = FALSE) sum(b[c(ZM_TSR, if (z_grz) ZM_TSR_GRZ)]) / (1 - sum(b[ZM_PM]))

# θ z 95% przedziałem z metody delta.
efekt_dlugookresowy <- function(b, V, z_grz = FALSE) {
  mianownik <- 1 - sum(b[ZM_PM])
  t <- theta(b, z_grz)
  g <- setNames(numeric(ncol(V)), colnames(V))
  g[c(ZM_TSR, if (z_grz) ZM_TSR_GRZ)] <- 1 / mianownik
  g[ZM_PM] <- t / mianownik
  se <- sqrt(drop(t(g) %*% V %*% g))
  c(theta = t, dolny = t - 1.96 * se, gorny = t + 1.96 * se)
}

# ---- Wkład ocieplenia ----------------------------------------------------------------

# Przyrost temperatury dT dziś i z 7 poprzednich dni oraz te same kolumny dla sezonu grzewczego.
macierz_przyrostow <- function(dT, grzewczy) {
  X <- vapply(0:LAGI, function(k) c(rep(dT[1], k), head(dT, length(dT) - k)), numeric(length(dT)))
  X <- cbind(X, X * grzewczy)
  colnames(X) <- c(ZM_TSR, ZM_TSR_GRZ)
  X
}

# Wkład ocieplenia w PM każdego dnia: c_t = Σ_k (b_k + g_k·grz_t)·ΔT_{t−k} + Σ_k f_k·c_{t−k}.
wklad_ocieplenia <- function(b, X) {
  zm <- intersect(colnames(X), names(b))
  as.numeric(stats::filter(X[, zm, drop = FALSE] %*% b[zm], b[ZM_PM], method = "recursive"))
}

# Wagi dni, przy których sum(wagi * x) = nachylenie średnich rocznych x. dni: rok każdego
# dnia wchodzącego do trendu, NA dla pozostałych.
wagi_trendu <- function(dni, lata) {
  odchylenie <- lata - mean(lata)
  ile <- as.vector(table(factor(dni, levels = lata)))
  wagi <- (odchylenie / sum(odchylenie^2) / ile)[match(dni, lata)]
  ifelse(is.na(wagi), 0, wagi)
}

# Trend średnich rocznych wkładu ocieplenia dla wielu zestawów współczynników naraz (kolumny B).
# Wkład to splot x_t = Σ_k b_k·ΔT_{t−k} z odpowiedzią impulsową h filtru opóźnień PM, więc
#   Σ_t w_t·c_t = Σ_j h_j · Σ_t w_t·x_{t−j}
# i filtrowanie całej serii osobno dla każdego losowania jest zbędne. h gaśnie w kilka
# tygodni, dlatego wystarcza ROZBIEG wyrazów.
trendy_wkladu <- function(B, sploty) {
  zm <- intersect(colnames(sploty), rownames(B))
  h <- matrix(0, nrow = LAGI + ROZBIEG, ncol = ncol(B))   # pierwsze LAGI wierszy: przed impulsem
  h[LAGI + 1, ] <- 1
  for (i in LAGI + 2:ROZBIEG) h[i, ] <- colSums(B[ZM_PM, , drop = FALSE] * h[i - 1:LAGI, , drop = FALSE])
  colSums(h[-(1:LAGI), , drop = FALSE] * (sploty[, zm] %*% B[zm, , drop = FALSE]))
}

# Σ_t w_t·X_{t−j} dla j = 0..ROZBIEG−1 (wiersze) i każdej kolumny X.
sploty_z_wagami <- function(X, wagi) {
  n <- nrow(X)
  wynik <- t(vapply(seq_len(ROZBIEG) - 1, function(j) {
    drop(crossprod(X[seq_len(n - j), ], wagi[seq_len(n - j) + j]))
  }, numeric(ncol(X))))
  colnames(wynik) <- colnames(X)
  wynik
}

# ---- Analiza jednej serii --------------------------------------------------------------

# seria: data, pm; temp: data, tsr; trend: wynik trend_ocieplenia().
# Zwraca wyniki, współczynniki i średnie roczne dla modeli M1–M3.
analizuj <- function(seria, temp, trend, stacja, wskaznik) {
  d    <- przygotuj_dane(seria, temp)
  lata <- lata_z_pokryciem(d$data[!is.na(d$pm)])
  if (length(lata) < 5) stop("Za mało pełnych lat (", length(lata), ") dla ", stacja, " ", wskaznik, call. = FALSE)

  t0     <- min(lata) + 0.5                   # scenariusz: klimat z połowy pierwszego pełnego roku
  dT     <- przyrost_temperatury(d$data, t0, trend$na_rok)
  X      <- macierz_przyrostow(dT, d$grzewczy)
  dni    <- ifelse(!is.na(d$pm) & d$rok %in% lata, d$rok, NA)
  srednie_roczne_z <- function(x) as.numeric(tapply(x, factor(dni, levels = lata), mean))
  zakres_lat <- max(lata) - min(lata)
  podzial    <- floor(median(lata))           # koniec pierwszej połowy okresu (test stabilności θ)

  pm_roczne <- srednie_roczne_z(d$pm)
  dT_roczne <- srednie_roczne_z(dT)
  trend_pm  <- nachylenie(pm_roczne, lata)
  if (trend_pm >= 0) {
    stop(stacja, " ", wskaznik, ": stężenie nie spada, więc udział ocieplenia w spadku nie ma sensu.", call. = FALSE)
  }
  sploty <- sploty_z_wagami(X, wagi_trendu(dni, lata))

  licz_model <- function(nazwa) {
    zmienne <- MODELE[[nazwa]]$zmienne
    z_grz   <- nazwa == "M3"
    model   <- dopasuj(zmienne, d)
    b       <- coef(model)
    if (anyNA(b)) {
      stop("Model ", nazwa, ": współliniowe zmienne (", paste(names(b)[is.na(b)], collapse = ", "), ")", call. = FALSE)
    }
    V      <- vcov_hac(model)
    se     <- sqrt(diag(V))
    th     <- efekt_dlugookresowy(b, V)                          # M3: poza sezonem grzewczym
    th_grz <- efekt_dlugookresowy(b, V, z_grz)
    # Stabilność: θ osobno w dwóch połowach okresu (w M3 – efekt w sezonie grzewczym).
    # Model zakłada stałe θ; jeśli wpływ temperatury słabnie, wkład ocieplenia jest zawyżony.
    th_polowy <- vapply(list(d$rok <= podzial, d$rok > podzial),
                        function(maska) theta(coef(dopasuj(zmienne, d[maska, ])), z_grz), numeric(1))

    wklad  <- srednie_roczne_z(wklad_ocieplenia(b, X))
    # Niepewność udziału: współczynniki z N(β̂, V_HAC), trend temperatury i trend pyłu.
    zm     <- intersect(c(ZM_TSR, ZM_TSR_GRZ, ZM_PM), names(b))
    losy   <- b[zm] + crossprod(chol(V[zm, zm]), matrix(rnorm(LOSOWANIA * length(zm)), nrow = length(zm)))
    losowe <- trendy_wkladu(losy, sploty) * (1 + trend$blad_wzgledny * rnorm(LOSOWANIA)) /
      (trend_pm + blad_nachylenia(pm_roczne, lata) * rt(LOSOWANIA, length(lata) - 2))

    list(
      wyniki = data.frame(
        stacja = stacja, wskaznik = wskaznik, model = nazwa, opis = MODELE[[nazwa]]$opis,
        lata_od = min(lata), lata_do = max(lata), lat = length(lata), dni_w_modelu = nobs(model),
        r2 = summary(model)$r.squared,
        theta_ug_na_C = th[["theta"]], theta_dolny = th[["dolny"]], theta_gorny = th[["gorny"]],
        theta_grzewczy = th_grz[["theta"]], theta_grzewczy_dolny = th_grz[["dolny"]],
        theta_grzewczy_gorny = th_grz[["gorny"]],
        polowa_do_roku = podzial, theta_1_polowa = th_polowy[1], theta_2_polowa = th_polowy[2],
        ocieplenie_C = nachylenie(dT_roczne, lata) * zakres_lat,
        zmiana_pm = trend_pm * zakres_lat,
        wklad_ocieplenia = nachylenie(wklad, lata) * zakres_lat,
        udzial = nachylenie(wklad, lata) / trend_pm,
        udzial_dolny = quantile(losowe, 0.025, names = FALSE), udzial_gorny = quantile(losowe, 0.975, names = FALSE)
      ),
      wspolczynniki = data.frame(
        stacja = stacja, wskaznik = wskaznik, model = nazwa, zmienna = names(b),
        wspolczynnik = unname(b), blad_hac = unname(se), t = unname(b / se), p = unname(2 * pnorm(-abs(b / se)))
      ),
      roczne = data.frame(
        stacja = stacja, wskaznik = wskaznik, model = nazwa, rok = lata,
        dni_z_pomiarem = as.vector(table(factor(dni, levels = lata))), pm_zmierzone = pm_roczne,
        przyrost_temp_C = dT_roczne, wklad_ocieplenia = wklad, pm_bez_ocieplenia = pm_roczne - wklad
      )
    )
  }
  polacz_tabele(lapply(names(MODELE), licz_model))
}

# Lista wyników (po jednym na model lub serię) → jedna tabela każdego rodzaju.
polacz_tabele <- function(czesci) {
  sapply(c("wyniki", "wspolczynniki", "roczne"), function(nazwa) {
    tabela <- do.call(rbind, lapply(czesci, `[[`, nazwa))
    rownames(tabela) <- NULL
    tabela
  }, simplify = FALSE)
}
