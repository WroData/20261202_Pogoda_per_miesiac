# =============================================================================
#  Zapis plików XLSX bez pakietów z kodem natywnym
# =============================================================================
#
#  openxlsx i writexl ładują własne biblioteki DLL, które Windows (Kontrola
#  inteligentnych aplikacji) potrafi zablokować. Plik .xlsx to archiwum ZIP
#  z kilkoma plikami XML – składamy je tutaj sami, a pakujemy pakietem zip
#  albo, gdy jest niedostępny, systemowym tar.exe.
#
#  Wymaga wspolne.R (zapisz_utf8, podmien_plik).
# =============================================================================

NAGLOWEK_XML <- '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
NS_GLOWNA    <- "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
NS_RELACJE   <- "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

xml_esc <- function(x) {
  x <- gsub("&", "&amp;", x, fixed = TRUE)
  x <- gsub("<", "&lt;", x, fixed = TRUE)
  x <- gsub(">", "&gt;", x, fixed = TRUE)
  gsub("\"", "&quot;", x, fixed = TRUE)
}

argb <- function(hex) paste0("FF", toupper(sub("^#", "", hex)))

# 1 → "A", 27 → "AA"
litera_kolumny <- function(i) {
  vapply(i, function(n) {
    s <- ""
    while (n > 0) {
      s <- paste0(LETTERS[(n - 1) %% 26 + 1], s)
      n <- (n - 1) %/% 26
    }
    s
  }, character(1))
}

# Komórki jednej kolumny: wartości (liczby, tekst lub NA) i numery stylów.
komorki <- function(kolumna, wiersze, wartosci, style) {
  ref <- paste0(litera_kolumny(kolumna), wiersze)
  ifelse(
    is.na(wartosci),
    sprintf('<c r="%s" s="%d"/>', ref, style),
    if (is.numeric(wartosci)) {
      sprintf('<c r="%s" s="%d"><v>%s</v></c>', ref, style, as.character(wartosci))
    } else {
      sprintf('<c r="%s" s="%d" t="inlineStr"><is><t xml:space="preserve">%s</t></is></c>',
              ref, style, xml_esc(wartosci))
    }
  )
}

# Arkusz z macierzy fragmentów XML komórek (wiersze × kolumny).
arkusz_xml <- function(macierz_komorek, szerokosci, zamroz = FALSE) {
  wiersze <- vapply(seq_len(nrow(macierz_komorek)), function(i) {
    sprintf('<row r="%d">%s</row>', i, paste(macierz_komorek[i, ], collapse = ""))
  }, character(1))
  kolumny <- sprintf('<col min="%d" max="%d" width="%s" customWidth="1"/>',
                     seq_along(szerokosci), seq_along(szerokosci), szerokosci)
  panel <- if (zamroz) {
    paste0('<pane xSplit="1" ySplit="1" topLeftCell="B2" activePane="bottomRight" state="frozen"/>',
           '<selection pane="bottomRight" activeCell="B2" sqref="B2"/>')
  } else {
    ""
  }
  paste0(
    NAGLOWEK_XML,
    sprintf('<worksheet xmlns="%s" xmlns:r="%s">', NS_GLOWNA, NS_RELACJE),
    '<sheetViews><sheetView workbookViewId="0" showGridLines="0">', panel, "</sheetView></sheetViews>",
    '<sheetFormatPr defaultRowHeight="15"/>',
    "<cols>", paste(kolumny, collapse = ""), "</cols>",
    "<sheetData>", paste(wiersze, collapse = ""), "</sheetData>",
    "</worksheet>"
  )
}

spakuj_xlsx <- function(katalog, plik) {
  if (requireNamespace("zip", quietly = TRUE)) {
    zip::zipr(plik, file.path(katalog, c("[Content_Types].xml", "_rels", "xl")), include_directories = FALSE)
  } else {
    # Lista plików zamiast folderów, żeby w archiwum nie było wpisów folderów.
    pliki <- list.files(katalog, recursive = TRUE, all.files = TRUE)
    system2("tar", c("--format", "zip", "-cf", shQuote(plik), "-C", shQuote(katalog), shQuote(pliki)))
  }
  if (!file.exists(plik)) stop("Nie udało się spakować pliku XLSX.", call. = FALSE)
}

# arkusze: nazwany wektor, nazwa arkusza → XML z arkusz_xml(); style: zawartość styles.xml.
zapisz_xlsx <- function(arkusze, style, plik) {
  dir.create(dirname(plik), showWarnings = FALSE, recursive = TRUE)
  tmp <- tempfile("xlsx_")
  dir.create(tmp)
  on.exit(unlink(tmp, recursive = TRUE), add = TRUE)
  k <- seq_along(arkusze)
  typ <- "application/vnd.openxmlformats-officedocument.spreadsheetml"
  czesc <- function(sciezka, rodzaj) {
    sprintf('<Override PartName="/xl/%s" ContentType="%s.%s+xml"/>', sciezka, typ, rodzaj)
  }

  zapisz_utf8(c(
    NAGLOWEK_XML,
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">',
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>',
    '<Default Extension="xml" ContentType="application/xml"/>',
    czesc("workbook.xml", "sheet.main"),
    czesc(sprintf("worksheets/sheet%d.xml", k), "worksheet"),
    czesc("styles.xml", "styles"),
    "</Types>"), file.path(tmp, "[Content_Types].xml"))
  relacje <- function(...) {
    c(NAGLOWEK_XML, '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
      ..., "</Relationships>")
  }
  relacja <- function(id, rodzaj, cel) {
    sprintf('<Relationship Id="rId%d" Type="%s/%s" Target="%s"/>', id, NS_RELACJE, rodzaj, cel)
  }
  zapisz_utf8(relacje(relacja(1L, "officeDocument", "xl/workbook.xml")), file.path(tmp, "_rels", ".rels"))
  zapisz_utf8(relacje(relacja(k, "worksheet", sprintf("worksheets/sheet%d.xml", k)),
                      relacja(length(k) + 1L, "styles", "styles.xml")),
              file.path(tmp, "xl", "_rels", "workbook.xml.rels"))
  zapisz_utf8(c(
    NAGLOWEK_XML,
    sprintf('<workbook xmlns="%s" xmlns:r="%s">', NS_GLOWNA, NS_RELACJE),
    "<bookViews><workbookView/></bookViews><sheets>",
    sprintf('<sheet name="%s" sheetId="%d" r:id="rId%d"/>', xml_esc(names(arkusze)), k, k),
    "</sheets></workbook>"), file.path(tmp, "xl", "workbook.xml"))
  zapisz_utf8(style, file.path(tmp, "xl", "styles.xml"))
  for (i in k) {
    zapisz_utf8(arkusze[[i]], file.path(tmp, "xl", "worksheets", sprintf("sheet%d.xml", i)))
  }

  gotowy <- paste0(tmp, ".xlsx")
  on.exit(unlink(gotowy), add = TRUE)
  spakuj_xlsx(normalizePath(tmp, winslash = "/"), normalizePath(gotowy, winslash = "/", mustWork = FALSE))
  tymczasowy <- paste0(plik, ".part")
  file.copy(gotowy, tymczasowy, overwrite = TRUE)
  podmien_plik(tymczasowy, plik)
}
