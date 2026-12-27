# Wczytuje moduły z src/ dla testów R. Testy to zwykłe stopifnot(), bez pakietu testthat,
# którego bibliotekę DLL Windows potrafi zablokować.
KATALOG_SRC <- Sys.getenv("KATALOG_SRC")
stopifnot("ustaw KATALOG_SRC (robi to tests/test_skrypty_r.py)" = nzchar(KATALOG_SRC))
source(file.path(KATALOG_SRC, "wspolne.R"), encoding = "UTF-8")

blisko <- function(a, b, tolerancja = 1e-9) isTRUE(all.equal(unname(a), unname(b), tolerance = tolerancja))
blad <- function(kod) tryCatch({ kod; NA_character_ }, error = conditionMessage)
dni <- function(od, do) seq(as.Date(od), as.Date(do), by = "day")
temperatury <- function(data, tsr) data.frame(data = data, rok = rok_z(data), mies = mies_z(data), tsr = tsr)
