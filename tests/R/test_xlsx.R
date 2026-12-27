# Testy src/xlsx.R (zawartość pliku sprawdza tests/test_skrypty_r.py, otwierając go w openpyxl)
source(file.path(Sys.getenv("KATALOG_TESTOW_R"), "przygotuj.R"), encoding = "UTF-8")
source(file.path(KATALOG_SRC, "xlsx.R"), encoding = "UTF-8")

stopifnot(
  "litery kolumn" = litera_kolumny(c(1, 26, 27, 52, 53, 702, 703)) == c("A", "Z", "AA", "AZ", "BA", "ZZ", "AAA"),
  "znaki specjalne XML" = xml_esc("a<b & \"c\">d") == "a&lt;b &amp; &quot;c&quot;&gt;d",
  "liczba, brak" = komorki(2, 1:2, c(1.5, NA), 7) == c('<c r="B1" s="7"><v>1.5</v></c>', '<c r="B2" s="7"/>'),
  "tekst" = grepl("<t xml:space=\"preserve\">a &amp; b</t>", komorki(1, 1, "a & b", 0), fixed = TRUE)
)

# Nieudany zapis nie kasuje starego pliku.
plik <- file.path(tempfile("xlsx test "), "a.xlsx")
arkusz <- arkusz_xml(cbind(komorki(1, 1:2, c("Miesiąc", "Paź"), 0)), szerokosci = 10)
zapisz_xlsx(list(Dane = arkusz), "<styleSheet/>", plik)
stary <- readBin(plik, "raw", 1e5)
spakuj_xlsx <- function(...) stop("awaria")
stopifnot("awaria" == blad(zapisz_xlsx(list(Dane = arkusz), "<styleSheet/>", plik)),
          identical(readBin(plik, "raw", 1e5), stary), list.files(dirname(plik)) == "a.xlsx")
cat("OK\n")
