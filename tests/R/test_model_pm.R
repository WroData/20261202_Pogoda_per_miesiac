# Testy src/model_pm.R na sztucznych danych o znanej prawdzie
source(file.path(Sys.getenv("KATALOG_TESTOW_R"), "przygotuj.R"), encoding = "UTF-8")
source(file.path(KATALOG_SRC, "model_pm.R"), encoding = "UTF-8")
set.seed(1)

# ---- Trend i daty ----
x <- c(2012, 2013, 2015, 2020)
stopifnot(
  "nachylenie jak w lm()" = blisko(nachylenie(c(3, 1, 4, 1), x), coef(lm(c(3, 1, 4, 1) ~ x))[[2]]),
  "błąd nachylenia jak w lm()" = blisko(blad_nachylenia(c(3, 1, 4, 1), x),
                                        summary(lm(c(3, 1, 4, 1) ~ x))$coefficients[2, 2]),
  "połowa roku" = blisko(rok_dziesietny(as.Date("2023-07-02")), 2023.5),
  "koniec roku przestępnego" = rok_dziesietny(as.Date("2024-12-31")) < 2025,
  "opóźnienie" = identical(przesun(1:4, 2), c(NA, NA, 1L, 2L))
)

# Znana prawda: luty ociepla się o 0,06 °C/rok, pozostałe miesiące o 0,02; rok 2011 niepełny.
d <- dni("1981-01-01", "2011-06-30")
tempo <- ifelse(mies_z(d) == 2, 0.06, 0.02)
temp <- temperatury(d, 10 - mies_z(d) + tempo * (rok_z(d) - 1981))
trend <- suppressMessages(trend_ocieplenia(temp, od = 1981))
stopifnot(
  "trend miesięcy" = blisko(trend$na_rok, c(0.02, 0.06, rep(0.02, 10))),
  "do ostatniego pełnego roku" = trend$do == 2010,
  "idealnie liniowe ocieplenie ma zerowy błąd" = trend$blad_wzgledny < 1e-9,
  "przyrost od t0 wg miesiąca" = blisko(przyrost_temperatury(as.Date(c("2001-02-15", "2001-07-02")), 1991.5, trend$na_rok),
                                        c(0.06, 0.02) * (rok_dziesietny(as.Date(c("2001-02-15", "2001-07-02"))) - 1991.5)),
  "za krótki szereg temperatur" = grepl("trend ocieplenia liczymy od 1961", blad(trend_ocieplenia(temp, od = 1961)))
)

# ---- Pokrycie lat ----
d <- dni("2012-01-01", "2016-12-31")
bez_zimy    <- !(d >= "2013-01-10" & d <= "2013-01-31")   # styczeń 2013: 9 z 31 dni
z_przerwami <- !(rok_z(d) == 2014 & as.integer(format(d, "%d")) > 25)   # rok 2014: 82% dni
stopifnot("rok bez zimy i rok dziurawy odpadają" = lata_z_pokryciem(d[bez_zimy & z_przerwami]) == c(2012, 2015, 2016))

# ---- Symulacja: pył zależy od temperatury, opóźnień i od niczego więcej ----
# Ta sama pogoda i ten sam szum w dwóch światach: z ociepleniem i bez.
d <- dni("2010-01-01", "2020-12-31")
n <- length(d)
rok_dz <- rok_dziesietny(d)
pogoda <- 9 - 10 * cos(2 * pi * rok_dz) + as.numeric(arima.sim(list(ar = 0.7), n, sd = 2))
dT <- 0.3 * (rok_dz - 2010)                                # ocieplenie 0,3 °C/rok
szum <- rnorm(n, sd = 2)
B <- c(-0.9, 0.2, rep(0, 6))                               # wpływ temperatury dziś i wczoraj
F <- c(0.5, 0.1, rep(0, 5))                                # pamięć pyłu
symuluj <- function(tsr, spadek_emisji = 0) {
  wejscie <- 60 + stats::filter(tsr, B, sides = 1) - spadek_emisji * (rok_dz - 2010) + szum
  wejscie[1:7] <- wejscie[8]
  as.numeric(stats::filter(wejscie, F, method = "recursive", init = rep(140, 7)))
}
THETA <- sum(B) / (1 - sum(F))                             # -1,75 µg/m³ na °C
trend <- list(od = 1981, do = 2020, na_rok = rep(0.3, 12), blad_wzgledny = 0)
temp  <- temperatury(d, pogoda + dT)

z_ociepleniem <- symuluj(pogoda + dT)
bez_ocieplenia <- symuluj(pogoda)
wspolczynniki <- c(setNames(B, ZM_TSR), setNames(F, ZM_PM))
wklad <- wklad_ocieplenia(wspolczynniki, macierz_przyrostow(dT, 0 * dT))
po_rozbiegu <- 400:n
stopifnot("wkład ocieplenia = różnica między światami" =
            blisko(wklad[po_rozbiegu], (z_ociepleniem - bez_ocieplenia)[po_rozbiegu], 1e-6))

seria <- data.frame(data = d, pm = z_ociepleniem)[rok_z(d) >= 2011, ]
wynik <- analizuj(seria, temp, trend, "TEST", "PM10")
M1 <- wynik$wyniki[wynik$wyniki$model == "M1", ]
stopifnot(
  "θ odzyskane z danych" = abs(M1$theta_ug_na_C - THETA) < 0.1,
  "przedział θ zawiera prawdę" = M1$theta_dolny < THETA && THETA < M1$theta_gorny,
  "bez spadku emisji ocieplenie wyjaśnia cały spadek" = abs(M1$udzial - 1) < 0.15,
  "lata i modele" = identical(unique(wynik$roczne$rok), 2011:2020) && nrow(wynik$wyniki) == 3,
  "tabela roczna się domyka" = with(wynik$roczne, blisko(pm_zmierzone - wklad_ocieplenia, pm_bez_ocieplenia))
)

# Ten sam świat, ale emisje spadają tak, że ocieplenie odpowiada za 1/5 spadku. Bez trendu
# emisji w modelu M2 i M3 dawały tu 48%.
seria$pm <- symuluj(pogoda + dT, 4 * 0.3 * -sum(B))[rok_z(d) >= 2011]
wynik <- analizuj(seria, temp, trend, "TEST", "PM10")$wyniki
stopifnot(
  "udział 20% w każdym modelu" = abs(wynik$udzial - 0.2) < 0.03,
  "przedziały zawierają prawdę" = wynik$udzial_dolny < 0.2 & 0.2 < wynik$udzial_gorny
)
# Niepewny trend temperatury poszerza przedział, a nie przesuwa wyniku.
szerzej <- analizuj(seria, temp, replace(trend, "blad_wzgledny", 0.3), "TEST", "PM10")$wyniki
stopifnot(
  "wynik ten sam" = blisko(szerzej$udzial, wynik$udzial),
  "przedział szerszy" = szerzej$udzial_gorny - szerzej$udzial_dolny > 1.5 * (wynik$udzial_gorny - wynik$udzial_dolny)
)

# Pył, który rośnie: udział w „spadku” nie ma sensu.
seria$pm <- symuluj(pogoda + dT, -5)[rok_z(d) >= 2011]
stopifnot("rosnące stężenie to błąd" = grepl("nie spada", blad(analizuj(seria, temp, trend, "TEST", "PM10"))))
stopifnot("krótka seria to błąd" = grepl("Za mało pełnych lat",
                                         blad(analizuj(seria[rok_z(seria$data) < 2014, ], temp, trend, "TEST", "PM10"))))

# ---- Szybkie symulacje dają to samo co filtrowanie dzień po dniu ----
grz <- as.integer(mies_z(d) %in% SEZON_GRZEWCZY)
X <- macierz_przyrostow(dT, grz)
lata <- 2011:2020
rok_trendu <- ifelse(rok_z(d) %in% lata & seq_len(n) %% 5 != 0, rok_z(d), NA)   # co piąty dzień bez pomiaru
wagi <- wagi_trendu(rok_trendu, lata)
losowe <- rbind(matrix(rnorm(16 * 4, sd = 0.3), 16), matrix(runif(7 * 4, 0, 0.12), 7))
rownames(losowe) <- c(ZM_TSR, ZM_TSR_GRZ, ZM_PM)
powoli <- apply(losowe, 2, function(b) {
  sr <- tapply(wklad_ocieplenia(setNames(b, rownames(losowe)), X), factor(rok_trendu, lata), mean)
  nachylenie(as.numeric(sr), lata)
})
stopifnot("trendy_wkladu = filtr + średnie roczne + MNK" =
            blisko(trendy_wkladu(losowe, sploty_z_wagami(X, wagi)), powoli, 1e-8))

# ---- Błędy standardowe ----
# Wzorzec zweryfikowany: ten sam wzór policzony w numpy dwoma sposobami (macierzowo i jako suma
# po parach obserwacji odległych o najwyżej 4 dni, z wagami Bartletta).
y <- c(2, 1, 4, 3, 7, 5, 8, 6, 9, 12) + rep(c(0, 0.5, -0.5, 1), length.out = 120)
x1 <- rep(1:10, 12)
V <- vcov_hac(lm(y ~ x1))
stopifnot("Newey-West" = blisko(c(V[1, 1], V[1, 2], V[2, 2]),
                                c(0.0082055290968, -0.0018237766374, 0.0004870064215), 1e-8))

# Metoda delta kontra pochodna liczona numerycznie.
zm <- c(ZM_TSR, ZM_TSR_GRZ, ZM_PM)
b  <- setNames(c(-0.6, 0.1, rep(0.02, 6), rep(-0.05, 8), 0.7, rep(0.01, 6)), zm)
V  <- crossprod(matrix(rnorm(23 * 40, sd = 0.01), 40, dimnames = list(NULL, zm)))
for (z_grz in c(FALSE, TRUE)) {
  g <- vapply(zm, function(z) {
    krok <- replace(0 * b, match(z, zm), 1e-6)
    (theta(b + krok, z_grz) - theta(b - krok, z_grz)) / 2e-6
  }, numeric(1))
  e <- efekt_dlugookresowy(b, V, z_grz)
  stopifnot("przedział θ z metody delta" = blisko((e[["gorny"]] - e[["dolny"]]) / 2 / 1.96, sqrt(drop(g %*% V %*% g)), 1e-6))
}
cat("OK\n")
