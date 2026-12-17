# The reading functions against jsonlite: fromJSON(), parse_json(),
# read_json(), stream_in(), flatten() and rbind_pages(). The first part checks
# exact results and needs no other package. The second part compares with
# jsonlite where it is installed, over fixed and random documents and every
# set of the simplification arguments.
library(glazelite)
# Nothing to test where the package was built without its reader and writer;
# tests/availability.R covers that build.
if (!glazelite_available()) quit(save = "no", status = 0)

failures <- character()
check <- function(ok, what) if (!isTRUE(ok)) failures <<- c(failures, what)
same <- function(actual, expected, what) {
  if (!identical(actual, expected)) {
    failures <<- c(failures, paste0(what, "\n    got:      ", paste(deparse(actual), collapse = ""),
                                    "\n    expected: ", paste(deparse(expected), collapse = "")))
  }
}
fails <- function(expr, pattern = NULL) {
  message <- tryCatch({
    expr
    NULL
  }, error = conditionMessage)
  !is.null(message) && (is.null(pattern) || grepl(pattern, message, fixed = TRUE))
}
warns <- function(expr) {
  warned <- character()
  value <- withCallingHandlers(expr, warning = function(w) {
    warned <<- c(warned, conditionMessage(w))
    invokeRestart("muffleWarning")
  })
  list(value = value, warnings = warned)
}
messages <- function(expr) {
  said <- character()
  withCallingHandlers(expr, message = function(m) {
    said <<- c(said, conditionMessage(m))
    invokeRestart("muffleMessage")
  })
  said
}
temp <- function(text, ext = ".json") {
  path <- tempfile(fileext = ext)
  writeLines(text, path)
  path
}

## ---- input -------------------------------------------------------------------
# A character vector is joined with line breaks, as R gives the lines of a file
# or the output of a command.
same(fromJSON(c("[1,", "2]")), 1:2, "a vector of lines")
same(fromJSON(c('{"a": 1}', "")), list(a = 1L), "lines with an empty last line")
same(fromJSON(c("{", '  "a": [1, 2],', '  "b": "x"', "}")), list(a = 1:2, b = "x"),
     "lines as system2(stdout = TRUE) returns them")
same(fromJSON(c("[1,2]", "")), 1:2, "c(txt, \"\")")
same(parse_json(c("[1,", "2]")), list(1L, 2L), "parse_json() joins lines")
check(fails(fromJSON(c(NA, "1"))), "NA in the lines")
check(fails(fromJSON(NA_character_)), "NA string")
check(fails(fromJSON(character())), "no string")
check(fails(fromJSON(""), NULL) && fails(fromJSON("   ")), "empty text")
check(fails(fromJSON(1), "Argument 'txt' must be a JSON string, URL or file."), "a number for txt")
check(fails(fromJSON(list("[1]")), "Argument 'txt' must be a JSON string, URL or file."), "a list for txt")
check(fails(fromJSON(factor("[1]")), "Argument 'txt' must be a JSON string, URL or file."), "a factor for txt")

# Invalid text that names no file is a parse error, not a file error.
check(fails(fromJSON("not json")) && !fails(fromJSON("[1]")), "invalid text that is no file")
check(!grepl("cannot open", tryCatch(fromJSON("{oops"), error = conditionMessage), fixed = TRUE),
      "invalid text is not read as a file")

# A file path; text that is valid JSON is text even where it names a file.
local({
  dir <- tempfile()
  dir.create(dir)
  old <- setwd(dir)
  on.exit({ setwd(old); unlink(dir, recursive = TRUE) })
  writeLines("[7, 8]", "1")
  writeLines('{"a": [1, 2]}', "data.json")
  same(fromJSON("1"), 1L, "a file path that is also valid JSON")
  same(fromJSON("data.json"), list(a = 1:2), "a relative file path")
  same(fromJSON("data.json", simplifyVector = FALSE), list(a = list(1L, 2L)), "a file path without simplification")
  check(fails(parse_json("data.json")), "parse_json() reads no file path")
})
local({
  path <- temp('[{"id": 1, "p": {"x": 0.5}}, {"id": 2, "p": {"x": 1.5}}]')
  on.exit(unlink(path))
  frame <- data.frame(id = 1:2)
  frame$p <- data.frame(x = c(0.5, 1.5))
  same(fromJSON(path), frame, "a file path")
  same(fromJSON(path, flatten = TRUE), data.frame(id = 1:2, p.x = c(0.5, 1.5)), "a file path with flatten")
  same(read_json(path, simplifyVector = TRUE, flatten = TRUE), data.frame(id = 1:2, p.x = c(0.5, 1.5)), "read_json() with flatten")
  same(read_json(path, foo = 1), list(list(id = 1L, p = list(x = 0.5)), list(id = 2L, p = list(x = 1.5))),
       "read_json() ignores an unknown argument when it does not simplify")
  check(fails(read_json(path, simplifyVector = TRUE, foo = 1), "unused argument"),
        "read_json() rejects an unknown argument when it simplifies")
  same(read_json(path, TRUE, FALSE), list(list(id = 1L, p = list(x = 0.5)), list(id = 2L, p = list(x = 1.5))),
       "read_json() with simplifyDataFrame by position")
  check(fails(read_json(tempfile())), "read_json() of a file that does not exist")
})

# Connections: read to their end, opened and closed if they were not open.
local({
  path <- temp('{"a": [1, 2], "b": "é"}')
  on.exit(unlink(path))
  con <- file(path)
  same(fromJSON(con), list(a = 1:2, b = "é"), "an unopened connection")
  check(fails(isOpen(con)), "an unopened connection is closed again")
  con <- file(path, "rb")
  same(parse_json(con), list(a = list(1L, 2L), b = "é"), "an open binary connection")
  check(isOpen(con), "an open connection stays open")
  close(con)
  con <- file(path, "r")
  same(fromJSON(con), list(a = 1:2, b = "é"), "a connection open in text mode")
  close(con)
  same(fromJSON(textConnection(c("[1,", "2]"))), 1:2, "a textConnection")
  con <- rawConnection(charToRaw("[true, null]"))
  same(fromJSON(con), c(TRUE, NA), "a rawConnection")
  close(con)
  gz <- tempfile(fileext = ".json.gz")
  con <- gzfile(gz, "w")
  writeLines('[{"a": 1}, {"a": 2}]', con)
  close(con)
  same(fromJSON(gz), data.frame(a = 1:2), "a gzip-compressed file path")
  same(read_json(gz, simplifyVector = TRUE), data.frame(a = 1:2), "read_json() of a gzip-compressed file")
  same(fromJSON(gzfile(gz)), data.frame(a = 1:2), "a gzfile() connection")
  unlink(gz)
  bom <- tempfile(fileext = ".json")
  writeBin(c(as.raw(c(0xef, 0xbb, 0xbf)), charToRaw("[1, 2]")), bom)
  for (read in list(fromJSON, function(x) read_json(x, TRUE), function(x) fromJSON(file(x)))) {
    got <- warns(read(bom))
    same(got$value, 1:2, "a file with a byte-order mark")
    same(got$warnings, "JSON string contains (illegal) UTF8 byte-order-mark!", "the warning for a byte-order mark")
  }
  unlink(bom)
  con <- rawConnection(as.raw(c(0x5b, 0x22, 0xe9, 0x22, 0x5d)))
  check(fails(fromJSON(con)), "Latin-1 bytes from a connection")
  close(con)
})

# URLs are read through base::url() with jsonlite's Accept header. Here the
# function that opens the URL is replaced, so that no network is needed; the
# package's own tests of a local HTTP server are not part of R CMD check.
local({
  path <- temp('[{"a": 1}, {"a": 2}]')
  on.exit(unlink(path))
  seen <- character()
  ns <- asNamespace("glazelite")
  original <- get(".open_url", ns)
  check(grepl('headers = c(Accept = "application/json, text/*, */*")', paste(deparse(original), collapse = ""),
              fixed = TRUE), "the Accept header for URLs")
  unlockBinding(".open_url", ns)
  assign(".open_url", function(url) {
    seen <<- c(seen, url)
    file(path)
  }, envir = ns)
  on.exit({
    assign(".open_url", original, envir = ns)
    lockBinding(".open_url", ns)
  }, add = TRUE)
  same(fromJSON("https://example.org/data.json"), data.frame(a = 1:2), "a URL")
  same(fromJSON("http://example.org/data.json", simplifyVector = FALSE), list(list(a = 1L), list(a = 2L)), "a URL without simplification")
  same(seen, c("https://example.org/data.json", "http://example.org/data.json"), "the URLs that were opened")
  same(fromJSON('"https://example.org"'), "https://example.org", "a JSON string that holds a URL")
  check(fails(fromJSON(paste0("https://example.org/", strrep("a", 2100)))), "a URL of 2084 bytes or more is text")
  same(length(seen), 2L, "no URL opened for JSON text or long text")
  check(fails(parse_json("https://example.org/data.json")), "parse_json() reads no URL")
  # read_json() reads a URL too, as jsonlite's does with file(); a path
  # still goes to the native file reader.
  same(read_json("https://example.org/r.json"), list(list(a = 1L), list(a = 2L)), "read_json() of a URL")
  same(read_json("HTTP://example.org/r.json", simplifyVector = TRUE), data.frame(a = 1:2),
       "read_json() of a URL with simplification")
  same(read_json("file:///nowhere/r.json"), list(list(a = 1L), list(a = 2L)), "read_json() of a file URL")
  same(read_json(path), list(list(a = 1L), list(a = 2L)), "read_json() of a path")
  same(seen[-(1:2)], c("https://example.org/r.json", "HTTP://example.org/r.json", "file:///nowhere/r.json"),
       "the URLs that read_json() opened")
})

## ---- a byte-order mark in a string, numbers beyond the range of a double -----------------
# jsonlite skips a byte-order mark at the start of a string with a warning,
# as it does in a file or a connection.
local({
  bom_text <- rawToChar(c(as.raw(c(0xef, 0xbb, 0xbf)), charToRaw('{"a":[1,2]}')))
  for (read in list(fromJSON, parse_json)) {
    got <- warns(read(bom_text))
    same(got$warnings, "JSON string contains (illegal) UTF8 byte-order-mark!", "a byte-order mark in a string warns")
    same(got$value$a, if (identical(read, fromJSON)) 1:2 else list(1L, 2L), "a byte-order mark in a string is skipped")
  }
  same(warns(fromJSON(c(bom_text, " ")))$value, list(a = 1:2), "a byte-order mark in joined lines")
  op <- options(warn = 2)
  check(fails(fromJSON(bom_text), "byte-order-mark"), "the warning about a byte-order mark under warn = 2")
  options(op)
  check(!validate(bom_text), "validate() rejects a byte-order mark, as jsonlite's does")
})
# Valid JSON numbers beyond the range of a double are Inf, -Inf or 0, as in
# jsonlite (strtod), also for validate(), minify() and prettify().
huge <- paste0("[1e400, -1e400, 2e-324, 1e-400, -0.5e-999, ", strrep("9", 310), ", 0.238e21661, 1.5]")
same(fromJSON(huge), c(Inf, -Inf, 0, 0, 0, Inf, Inf, 1.5), "numbers beyond the range of a double")
same(parse_json(huge)[[1]], Inf, "a number beyond the range of a double without simplification")
same(fromJSON('{"a": 1e400, "b": [1e400, 1]}'), list(a = Inf, b = c(Inf, 1)), "such numbers in an object")
same(fromJSON('[{"a": 1e400}, {"a": 2}]'), data.frame(a = c(Inf, 2)), "such numbers in a data frame")
same(fromJSON("[[1e400, 1], [2, 3]]"), matrix(c(Inf, 2, 1, 3), 2), "such numbers in a matrix")
same(fromJSON('[1, 1e400]', bigint_as_char = TRUE), c(1, Inf), "such numbers with bigint_as_char")
check(isTRUE(validate(huge)), "validate() accepts numbers beyond the range of a double")
same(as.character(minify(" [ 1e400 , 1e-400 ] ")), "[1e400,1e-400]", "minify() keeps such numbers")
same(as.character(prettify("[1e400]", indent = 2)), "[\n  1e400\n]", "prettify() keeps such numbers")
for (bad in c("[1e]", "[1e400.5]", "[01e400]", "[1e+]", "[-]", "[.1e400]")) {
  check(fails(fromJSON(bad)), paste("still invalid:", bad))
  check(!validate(bad), paste("validate() still rejects:", bad))
}

## ---- arguments ---------------------------------------------------------------
same(fromJSON("[1, 2]", foo = 1, simplifyVector = FALSE), list(1L, 2L), "an unknown argument without simplification")
check(fails(fromJSON("[1, 2]", foo = 1), "unused argument"), "an unknown argument with simplification")
same(fromJSON("[1, 2]", simplifyDate = FALSE, homoList = FALSE, simplifySubMatrix = FALSE), 1:2,
     "arguments of jsonlite's simplification are accepted")
check(fails(fromJSON("[[1, 2]]", columnmajor = TRUE)), "columnmajor = TRUE")
same(messages(fromJSON("[1]", unicode = TRUE)), "Argument unicode has been deprecated. glazelite always parses unicode.\n",
     "the message for unicode")
check(length(messages(fromJSON("[1]", validate = TRUE))) == 1L, "the message for validate")
check(fails(fromJSON("[1]", simplifyVector = NA)), "simplifyVector = NA")
check(fails(fromJSON("[1]", flatten = "yes")), "flatten = \"yes\"")
check(fails(fromJSON("[1]", bigint_as_char = NA)), "bigint_as_char = NA")

# simplifyDataFrame works without simplifyVector, as in jsonlite: the values
# in the data frame are simplified, the rest is not.
records <- '{"rows": [{"a": 1, "t": [1, 2]}, {"a": 2, "t": [3]}], "v": [1, 2]}'
expected <- data.frame(a = 1:2)
expected$t <- list(1:2, 3L)
same(fromJSON(records, simplifyVector = FALSE, simplifyDataFrame = TRUE), list(rows = expected, v = list(1L, 2L)),
     "simplifyDataFrame without simplifyVector")
same(parse_json('[{"a": 1}, {"a": 2}]', simplifyDataFrame = TRUE), data.frame(a = 1:2),
     "parse_json() with simplifyDataFrame")
m <- matrix(1:4, 2, byrow = TRUE)
same(fromJSON('[{"m": [[1, 2], [3, 4]]}, {"m": [[1, 2], [3, 4]]}]', simplifyVector = FALSE, simplifyDataFrame = TRUE,
              simplifyMatrix = TRUE)$m, list(m, m), "matrices in a data frame without simplifyVector")

# parse_json()
same(parse_json('{"a": [1, 2], "b": null}'), list(a = list(1L, 2L), b = NULL), "parse_json() does not simplify")
same(parse_json('{"a": [1, 2]}', simplifyVector = TRUE), list(a = 1:2), "parse_json() with simplifyVector")
same(parse_json('[[1, 2], [3, 4]]', TRUE), m, "parse_json() simplifies matrices with simplifyVector")
same(parse_json(1), 1L, "parse_json() of a number")
same(parse_json('[1, 2]', foo = 1), list(1L, 2L), "parse_json() ignores an unknown argument")

## ---- bigint_as_char ------------------------------------------------------------
big <- "9007199254740993"
same(fromJSON(big, bigint_as_char = TRUE), big, "a large integer")
same(fromJSON(big), 9007199254740992, "a large integer without bigint_as_char")
same(fromJSON(sprintf("[1, %s, null]", big), bigint_as_char = TRUE), c("1", big, NA), "a vector with a large integer")
same(fromJSON(sprintf("[0.5, %s, 3000000000, -7]", big), bigint_as_char = TRUE), c("0.5", big, "3e+09", "-7"),
     "how the other numbers are written")
same(fromJSON("[9007199254740992, -9007199254740992, 9223372036854775808, 1.5e300, 12345678901234567890.0]", bigint_as_char = TRUE),
     # 2^63, 1.5e300 and 12345678901234567890 as hex literals, which R reads
     # exactly also where long double is double (arm64 macOS).
     c(9007199254740992, -9007199254740992, 0x1p+63, 0x1.1eb2d66005835p+997, 0x1.56a95319d63e1p+63),
     "numbers that stay doubles")
# -2^63 is not read as text (as in jsonlite) but as a double, which R's
# as.character() then writes: "-9223372036854775808" on most platforms, and
# other digits behind the 17th where R formats less exactly (Windows on
# arm64 gives "-9223372036854776028").
same(fromJSON("[9223372036854775807, -9223372036854775807, -9223372036854775808]", bigint_as_char = TRUE),
     c("9223372036854775807", "-9223372036854775807", as.character(-2^63)), "the limits of 64-bit integers")
same(fromJSON("[9223372036854775807, -9223372036854775808]", bigint_as_char = TRUE, simplifyVector = FALSE)[[2]], -2^63,
     "-2^63 is a double")
same(fromJSON(sprintf("[[1, 2], [3, %s]]", big), bigint_as_char = TRUE), matrix(c("1", "2", "3", big), 2, byrow = TRUE),
     "a matrix with a large integer")
same(fromJSON(sprintf("[[[1, 2], [3, 4]], [[5, 6], [7, %s]]]", big), bigint_as_char = TRUE)[2, 2, 2], big,
     "an array with a large integer")
same(fromJSON(sprintf('[{"a": 1, "b": 0.5}, {"a": %s, "b": 1}]', big), bigint_as_char = TRUE),
     data.frame(a = c("1", big), b = c(0.5, 1)), "a data frame column with a large integer")
same(fromJSON(sprintf('[{"a": %s}, {"a": 2}]', big), simplifyVector = FALSE, bigint_as_char = TRUE),
     list(list(a = big), list(a = 2L)), "a large integer without simplification")
same(parse_json(sprintf('{"id": %s}', big), bigint_as_char = TRUE), list(id = big), "parse_json() with bigint_as_char")
local({
  path <- temp(sprintf('{"id": [%s, 1]}', big))
  on.exit(unlink(path))
  same(read_json(path, bigint_as_char = TRUE), list(id = list(big, 1L)), "read_json() with bigint_as_char")
  same(read_json(path, TRUE, bigint_as_char = TRUE), list(id = c(big, "1")), "read_json() with simplification and bigint_as_char")
})

## ---- "_row" ------------------------------------------------------------------
# As in jsonlite, a "_row" field gives the row names of a data frame.
rows <- function(x) attr(x, "row.names")
same(fromJSON('[{"_row": "r1", "a": 1}, {"a": 2, "_row": "r2"}]'), data.frame(a = 1:2, row.names = c("r1", "r2")),
     "_row gives the row names")
same(rows(fromJSON('[{"_row": "r1", "a": 1}, {"a": 2}]')), c("r1", "NA_1"), "a missing _row")
same(rows(fromJSON('[{"_row": 5, "a": 1}, {"_row": 7.9, "a": 2}]')), c(5L, 7L), "numbers in _row")
same(.row_names_info(fromJSON('[{"_row": 1, "a": 1}, {"_row": 2, "a": 2}]')), 2L, "_row 1, 2 gives the row names 1:2, as jsonlite stores them")
same(rows(fromJSON('[{"_row": true, "a": 1}, {"_row": null, "a": 2}]')), c("TRUE", "NA_1"), "booleans in _row")
got <- warns(fromJSON('[{"_row": "a", "v": 1}, {"_row": "a", "v": 2}, {"_row": null, "v": 3}, {"_row": "NA_1", "v": 4}]'))
same(rows(got$value), c("a", "a.1", "NA_1", "NA_1.1"), "duplicated names in _row")
same(got$warnings, "Duplicate names in \"_row\" field. Data frames must have unique row names.", "the warning for duplicated names")
got <- warns(fromJSON('[{"_row": 3, "v": 1}, {"_row": 3, "v": 2}]'))
same(list(.row_names_info(got$value), length(got$warnings)), list(2L, 1L), "duplicated numbers in _row")
got <- warns(fromJSON('[{"_row": 3000000000, "v": 1}]'))
same(list(rows(got$value), got$warnings), list("NA_1", "NAs introduced by coercion to integer range"),
     "a number outside the integer range in _row")
same(rows(fromJSON('[{"_row": 9007199254740993, "v": 1}]', bigint_as_char = TRUE)), "9007199254740993",
     "a large integer in _row")
same(fromJSON('[{"_row": "r1"}, {"_row": "r2"}]'), structure(list(), names = character(), class = "data.frame", row.names = c("r1", "r2")),
     "only _row")
same(rows(fromJSON('[{"id": 1, "p": {"_row": "x", "v": 1}}, {"id": 2, "p": {"_row": "y", "v": 2}}]')$p), c("x", "y"),
     "_row in a data frame column")
same(rows(fromJSON('{"d": [{"_row": "x", "v": 1}]}')$d), "x", "_row in a list")
same(fromJSON('[{"_row": "r1", "p": {"q": 1}}]', flatten = TRUE), data.frame(p.q = 1L, row.names = "r1"), "_row with flatten")
same(fromJSON('[{"_row": "r1", "a": 1}]', simplifyDataFrame = FALSE), list(list(`_row` = "r1", a = 1L)),
     "_row stays a field without data frames")
same(stream_in(textConnection(c('{"_row": "r1", "a": 1}', '{"_row": "r2", "a": 2}'))), data.frame(a = 1:2, row.names = c("r1", "r2")),
     "_row in stream_in()")
named <- data.frame(a = 1:2, b = c("x", "y"), row.names = c("u", "v"))
same(fromJSON(as.character(toJSON(named))), named, "a data frame with row names written and read")
same(fromYAML("- _row: r1\n  a: 1\n"), data.frame(`_row` = "r1", a = 1L, check.names = FALSE), "fromYAML() keeps _row")
## ---- flatten() -------------------------------------------------------------------
nested <- fromJSON('[{"id": 1, "p": {"x": 1, "q": {"r": 2}}, "s": "a", "l": [{"p": {"x": 1}}]},
                     {"id": 2, "p": {"x": 3, "q": {"r": 4}}, "s": "b", "l": []}]')
flat <- flatten(nested)
same(names(flat), c("id", "s", "l", "p.x", "p.q.r"), "the column order of flatten()")
same(flat$p.q.r, c(2L, 4L), "a column two levels down")
same(class(flat), "data.frame", "the class of flatten()")
same(attr(flat, "row.names"), 1:2, "the row names of flatten()")
same(names(flatten(nested, recursive = FALSE)), c("id", "s", "l", "p.x", "p.q"), "flatten(recursive = FALSE)")
check(is.data.frame(flatten(nested, recursive = FALSE)$p.q), "flatten(recursive = FALSE) keeps deeper data frames")
same(flatten(data.frame(a = 1:2)), data.frame(a = 1:2), "flatten() of a flat data frame")
check(fails(flatten(list(a = 1))), "flatten() of a list")
same(names(fromJSON('[{"id": 1, "l": [{"p": {"x": 1}}]}]', flatten = TRUE)$l[[1]]), "p.x",
     "fromJSON(flatten = TRUE) flattens data frames in list columns")
same(fromJSON('{"a": [{"p": {"x": 1}}]}', flatten = TRUE), list(a = data.frame(p.x = 1L)),
     "fromJSON(flatten = TRUE) flattens data frames in lists")
same(fromJSON('{"a": [{"p": {"x": 1}}]}', flatten = TRUE, simplifyDataFrame = FALSE),
     list(a = list(list(p = list(x = 1L)))), "flatten without simplifyDataFrame")
zero <- fromJSON('[{"a": 1, "p": {}}]')
same(flatten(zero), data.frame(a = 1L), "a data frame column without columns")
empty <- data.frame(a = integer())
empty$p <- data.frame(x = numeric())
same(attr(flatten(empty), "row.names"), character(), "flatten() of no rows")

## ---- rbind_pages() ---------------------------------------------------------------
a <- data.frame(x = 1:2, y = c("a", "b"))
b <- data.frame(y = "c", z = 2.5)
same(rbind_pages(list(a, NULL, b)), data.frame(x = c(1L, 2L, NA), y = c("a", "b", "c"), z = c(NA, NA, 2.5)),
     "rbind_pages() fills missing columns")
same(rbind_pages(list()), data.frame(), "rbind_pages() of nothing")
# Matrix columns are stacked by rows, as in jsonlite; a page without the
# column adds rows of NA. Different widths cannot be combined.
local({
  m1 <- data.frame(id = 1:2); m1$m <- matrix(1:4, 2, dimnames = list(NULL, c("p", "q")))
  m2 <- data.frame(id = 3L); m2$m <- matrix(5:6, 1)
  r <- rbind_pages(list(m1, data.frame(id = 9L), m2))
  same(r$m, matrix(c(1L, 2L, NA, 5L, 3L, 4L, NA, 6L), 4, dimnames = list(NULL, c("p", "q"))),
       "rbind_pages() stacks matrix columns")
  same(nrow(r), 4L, "rbind_pages() with matrix columns keeps the rows")
  m4 <- data.frame(id = 1:2); m4$m <- matrix(1:4, 2)
  same(rbind_pages(list(m4, m4))$m, matrix(c(1:2, 1:2, 3:4, 3:4), 4), "rbind_pages() of matrices without names")
  m3 <- data.frame(id = 1L); m3$m <- matrix(1:3, 1)
  check(inherits(try(rbind_pages(list(m1, m3)), silent = TRUE), "try-error"),
        "rbind_pages() rejects matrix columns of different widths")
})
# Pages without rows keep the type of a list column with a class.
local({
  z <- data.frame(h = I(list()))
  for (k in 1:2) {
    h <- rbind_pages(rep(list(z), k))$h
    check(inherits(h, "AsIs") && is.list(h) && length(h) == 0L,
          sprintf("rbind_pages() of %d page(s) without rows keeps an I() list column", k))
  }
})
# A level NA made by addNA() is kept, as in jsonlite.
local({
  f <- data.frame(f = addNA(factor(c("a", NA))))
  same(levels(rbind_pages(list(f, f))$f), c("a", NA), "rbind_pages() keeps an NA level")
  same(levels(rbind_pages(list(data.frame(f = factor(c("a", NA))), f))$f), c("a", NA),
       "rbind_pages() keeps an NA level of a later page")
  same(levels(rbind_pages(list(data.frame(f = factor(c("a", NA)))))$f), "a",
       "rbind_pages() makes no NA level")
})
# A list column that a page lacks is NULL in its rows, also with I(), as in
# jsonlite.
same(rbind_pages(list(data.frame(a = 1, l = I(list(1:2))), data.frame(a = 2)))$l, I(list(1:2, NULL)),
     "rbind_pages() fills an I() list column with NULL")
local({
  with_list <- data.frame(a = 3)
  with_list$l <- list("x")
  same(rbind_pages(list(data.frame(a = 2), with_list, data.frame(a = NA)))$l, list(NULL, "x", NULL),
       "rbind_pages() fills a list column with NULL")
})
same(rbind_pages(list(data.frame(a = 1L), data.frame(a = 2.5)))$a, c(1, 2.5), "integer and double")
same(rbind_pages(list(data.frame(a = TRUE), data.frame(a = 2L)))$a, c(1L, 2L), "logical and integer")
same(rbind_pages(list(data.frame(a = NA), data.frame(a = "x")))$a, c(NA, "x"), "NA and character")
check(fails(rbind_pages(list(data.frame(a = 1L), data.frame(a = "x")))), "integer and character")
same(rbind_pages(list(data.frame(a = factor("u")), data.frame(a = factor(c("v", "u")))))$a, factor(c("u", "v", "u")),
     "factors")
same(rbind_pages(list(data.frame(a = factor("u")), data.frame(a = "w")))$a, c("u", "w"), "factor and character")
same(rbind_pages(list(data.frame(d = as.Date("2026-01-02")), data.frame(d = NA)))$d, as.Date(c("2026-01-02", NA)), "dates")
pages <- list(fromJSON('[{"id": 1, "p": {"x": 1}, "t": [1, 2]}]'), fromJSON('[{"id": 2, "p": {"y": "u"}}, {"id": 3}]'))
bound <- rbind_pages(pages)
same(bound$p, data.frame(x = c(1L, NA, NA), y = c(NA, "u", NA)), "data frame columns")
same(bound$t, list(1:2, NULL, NULL), "list columns")
same(attr(rbind_pages(list(data.frame(a = 1, row.names = "r"), data.frame(a = 2))), "row.names"), c("r", "...2"),
     "row names")
check(fails(rbind_pages(list(1:2))) && fails(rbind_pages(data.frame(a = 1))), "pages that are no data frames")

## ---- stream_in() -------------------------------------------------------------------
lines <- c('{"a": {"b": 1}, "c": "x"}', '{"a": {"b": 2}, "c": "y"}')
same(stream_in(textConnection(lines), flatten = TRUE), data.frame(c = c("x", "y"), a.b = 1:2), "stream_in() with flatten")
check(fails(stream_in(textConnection(lines), foo = 1), "unused argument"), "stream_in() with an unknown argument")
check(fails(stream_in(textConnection(lines), bigint_as_char = TRUE), "unused argument"), "stream_in() with bigint_as_char")
same(stream_in(textConnection(lines), simplifyDataFrame = FALSE)[[1]], list(a = list(b = 1L), c = "x"),
     "stream_in() without data frames")
local({
  path <- temp(lines, ".ndjson")
  on.exit(unlink(path))
  same(stream_in(path, flatten = TRUE), data.frame(c = c("x", "y"), a.b = 1:2), "stream_in() of a path with flatten")
  pages <- list()
  stream_in(path, handler = function(page) pages[[length(pages) + 1L]] <<- page, pagesize = 1, flatten = TRUE)
  same(rbind_pages(pages), data.frame(c = c("x", "y"), a.b = 1:2), "stream_in() pages with flatten")
  same(stream_in(path, verbose = TRUE, simplifyVector = FALSE)[[2]]$a$b, 2L, "stream_in() with verbose and simplifyVector")
})

## ---- compared with jsonlite ----------------------------------------------------------
if (requireNamespace("jsonlite", quietly = TRUE)) {
  outcome <- function(expr) tryCatch(suppressWarnings(expr), error = function(e) structure("error", class = "failed"))
  # jsonlite::rbind_pages() needs vctrs, which is no dependency of glazelite:
  # R CMD check --as-cran (and CRAN) can see jsonlite but not vctrs. Asked
  # with system.file(), since requireNamespace("vctrs") would make R CMD check
  # want vctrs in Suggests.
  have_vctrs <- nzchar(system.file(package = "vctrs"))
  agree <- function(g, j) identical(g, j) || (inherits(g, "failed") && inherits(j, "failed"))
  differences <- character()
  dump <- Sys.getenv("GLAZELITE_PARITY_DUMP")
  note <- function(what, doc) {
    if (nzchar(dump)) cat(what, "\n", doc, "\n\n", file = dump, append = TRUE)
    if (nchar(doc) > 160) doc <- paste0(substr(doc, 1, 160), "...")
    differences <<- c(differences, paste0(what, ": ", doc))
  }
  flags <- expand.grid(sv = c(TRUE, FALSE), sdf = c(TRUE, FALSE), sm = c(TRUE, FALSE),
                       flatten = c(FALSE, TRUE), bigint = c(FALSE, TRUE))
  compare_doc <- function(doc) {
    for (k in seq_len(nrow(flags))) {
      f <- flags[k, ]
      g <- outcome(fromJSON(doc, f$sv, f$sdf, f$sm, f$flatten, bigint_as_char = f$bigint))
      j <- outcome(jsonlite::fromJSON(doc, f$sv, f$sdf, f$sm, f$flatten, bigint_as_char = f$bigint))
      if (!agree(g, j)) {
        note(sprintf("fromJSON(sv = %s, sdf = %s, sm = %s, flatten = %s, bigint_as_char = %s)",
                     f$sv, f$sdf, f$sm, f$flatten, f$bigint), doc)
        return(FALSE)
      }
    }
    for (sv in c(FALSE, TRUE)) {
      if (!agree(outcome(parse_json(doc, sv)), outcome(jsonlite::parse_json(doc, sv)))) {
        note(sprintf("parse_json(simplifyVector = %s)", sv), doc)
        return(FALSE)
      }
    }
    x <- outcome(jsonlite::fromJSON(doc))
    if (is.data.frame(x)) {
      for (recursive in c(TRUE, FALSE)) {
        if (!agree(outcome(flatten(x, recursive)), outcome(jsonlite::flatten(x, recursive)))) {
          note(sprintf("flatten(recursive = %s)", recursive), doc)
          return(FALSE)
        }
      }
      if (nrow(x) > 1L && have_vctrs) {
        cut <- sort(sample.int(nrow(x), sample.int(min(3L, nrow(x) - 1L), 1L)))
        pages <- split(x, findInterval(seq_len(nrow(x)), cut + 1L))
        names(pages) <- NULL
        pages <- lapply(pages, function(p) { attr(p, "row.names") <- .set_row_names(nrow(p)); p })
        if (!agree(outcome(rbind_pages(pages)), outcome(jsonlite::rbind_pages(pages)))) {
          note("rbind_pages() of a split data frame", doc)
          return(FALSE)
        }
      }
    }
    TRUE
  }

  # Documents with a known difference, each with its reason. They are checked
  # to still differ, so that this list stays true.
  known <- c(
    "[1, \"a\", true]" = "arrays that mix scalar types stay lists; jsonlite coerces them",
    "[null, null]" = "an array of only null stays a list; jsonlite gives logical NA",
    "[[], [1]]" = "an empty array next to vectors stays list(); jsonlite also keeps list() but simplifies differently",
    "[{\"a\": 1}, null]" = "records next to null stay a list; jsonlite makes a data frame with a row of NA",
    "[{\"_row\": [\"x\"], \"a\": 1}]" = "a _row field of arrays stays a list column; jsonlite makes strings of the arrays",
    "[1e2]" = "1e2 is the integer 100 in glazelite and a double in jsonlite",
    "{\"a\": 1, \"a\": 2}" = "duplicate keys: glazelite keeps the last value only; jsonlite keeps both or the first",
    "[{\"$date\": 1}]" = "MongoDB dates are not turned into POSIXct",
    "[{\"a\": 1}, {\"a\": \"x\"}]" = "a field with scalars of different types keeps the records a list; jsonlite coerces the column",
    "[\"NA\"]" = "strings NA, NaN, Inf, -Inf stay strings; jsonlite reads them as numbers where no other string is next to them",
    "[{\"a\": \"NA\"}]" = "the same in a data frame column",
    "[\"-Inf\", null, \"Inf\"]" = "the same for infinite values",
    "[[[true], [false]], [[1], [2]]]" = "matrices of different types stay a list; jsonlite coerces them to one array",
    "[100000.0, 9007199254740993]" = "with bigint_as_char, a whole double written with a fraction is formatted as an integer"
  )
  for (doc in names(known)) {
    if (compare_doc(doc)) {
      failures <- c(failures, paste("no longer differs from jsonlite, remove it from the list:", doc))
    }
  }
  differences <- character()

  fixed_docs <- c(
    "1", "-2.5", "\"x\"", "true", "null", "[]", "{}", "[1, 2, 3]", "[1, 2.5]", "[1, null, 3]", "[\"a\", null]",
    "[true, false, null]", "[[1, 2], [3, 4]]", "[[1, 2], [3]]", "[[1, null], [3, 4]]", "[[[1, 2], [3, 4]], [[5, 6], [7, 8]]]",
    "[[\"a\", \"b\"], [\"c\", \"d\"]]", "[[true], [false]]", "{\"a\": [1, 2], \"b\": {\"c\": \"d\"}}",
    "[{\"a\": 1}, {\"a\": 2}]", "[{\"a\": 1}, {\"b\": 2}]", "[{\"a\": 1, \"b\": null}, {\"a\": null, \"b\": \"x\"}]",
    "[{\"a\": [1, 2]}, {\"a\": [3]}]", "[{\"a\": {\"b\": 1}}, {\"a\": {\"c\": 2}}]", "[{\"a\": {\"b\": {\"c\": 1}}}]",
    "[{\"a\": [{\"b\": 1}]}, {\"a\": [{\"b\": 2}, {\"b\": 3}]}]", "[{\"m\": [[1, 2], [3, 4]]}, {\"m\": [[5, 6], [7, 8]]}]",
    "[{\"a\": 1, \"p\": {}}]", "[{}, {}]", "[{\"a\": 2147483648}, {\"a\": 1}]", "[2147483647, -2147483647]",
    "[-2147483648]", "[3000000000]", "9007199254740993", "[9007199254740993, 1]", "[[9007199254740993, 1], [2, 3]]",
    "[{\"a\": 9007199254740993}, {\"a\": 1}]", "[12345678901234567890]", "[9223372036854775807]",
    "[-9223372036854775808]", "[0.1, 9007199254740993]", "\"\\u00e9\\ud83d\\ude00\"", "[\"line\\nbreak\", \"tab\\t\"]",
    "{\"\": 1}", "{\"a b\": {\"\": 2}}", "[{\"a\": {\"\": 1}}]", "[{\"\": {\"x\": 1}}]"
  )
  for (doc in fixed_docs) compare_doc(doc)

  # Random documents, without the known differences above: arrays hold one
  # scalar type, a field holds one kind of value, keys are unique, numbers
  # without a fraction have no exponent and no array holds only null.
  set.seed(20261216)
  scalar <- function(type) {
    switch(type,
      int = sample(c("0", "1", "-3", "42", "2147483647", "-2147483647", "3000000000", "-2147483648"), 1),
      dbl = sample(c("0.5", "-2.25", "3.125", "1234.5678", "2.5e-3", "-1.5E2", "0.1", "1.0"), 1),
      num = sample(c("7", "-1", "0.75", "2.5"), 1),
      big = sample(c("9007199254740993", "-9007199254740993", "12345678901234567890", "9223372036854775807",
                     "9007199254740992", "-9223372036854775808", "5"), 1),
      str = sample(c("\"a\"", "\"b c\"", "\"\\u00e9t\\u00e9\"", "\"\"", "\"x\\\"y\"", "\"\\ud83d\\ude00\""), 1),
      bool = sample(c("true", "false"), 1))
  }
  scalars <- c("int", "dbl", "num", "big", "str", "bool")
  maybe_null <- function(text, p = 0.15) if (runif(1) < p) "null" else text
  vector_of <- function(type, n = sample(1:4, 1)) {
    items <- vapply(seq_len(n), function(i) maybe_null(scalar(type)), "")
    if (all(items == "null")) items[1] <- scalar(type)
    paste0("[", paste(items, collapse = ", "), "]")
  }
  matrix_of <- function(type, dims) {
    if (length(dims) == 1L) return(vector_of(type, dims))
    paste0("[", paste(replicate(dims[1], matrix_of(type, dims[-1])), collapse = ", "), "]")
  }
  # A schema: for every key the kind of value it holds.
  schema <- function(depth) {
    n <- sample(1:4, 1)
    kinds <- sample(c(scalars, if (depth > 0) c("obj", "vec", "rec", "mat")), n, replace = TRUE)
    keys <- sample(c("a", "b", "id", "name", "x.y", "value", "Z", "_row"), n)
    # A "_row" field of arrays or objects is a known difference.
    kinds[keys == "_row"] <- sample(c("str", "int", "dbl", "bool", "big"), 1)
    lapply(setNames(kinds, keys), function(kind) {
      list(kind = kind, type = sample(scalars, 1), sub = if (kind %in% c("obj", "rec")) schema(depth - 1) else NULL,
           dims = sample(1:3, sample(2:3, 1), replace = TRUE))
    })
  }
  record <- function(s) {
    keep <- runif(length(s)) < 0.85
    fields <- vapply(names(s)[keep], function(key) {
      f <- s[[key]]
      value <- switch(f$kind,
        obj = record(f$sub),
        vec = vector_of(f$type),
        rec = records(f$sub, sample(1:3, 1)),
        mat = matrix_of(f$type, f$dims),
        scalar(f$kind))
      paste0("\"", key, "\": ", maybe_null(value, 0.1))
    }, "")
    paste0("{", paste(fields, collapse = ", "), "}")
  }
  records <- function(s, n) paste0("[", paste(replicate(n, record(s)), collapse = ", "), "]")
  document <- function() {
    switch(sample(c("records", "records", "object", "vector", "matrix", "list"), 1),
      records = records(schema(2), sample(1:6, 1)),
      object = record(schema(2)),
      vector = vector_of(sample(scalars, 1), sample(1:6, 1)),
      matrix = matrix_of(sample(scalars, 1), sample(1:3, sample(2:3, 1), replace = TRUE)),
      list = {
        type <- sample(scalars, 1)
        s <- schema(1)
        paste0("[", paste(replicate(sample(1:3, 1), switch(sample(3, 1), record(s), vector_of(type), matrix_of(type, c(2L, 2L)))), collapse = ", "), "]")
      })
  }
  for (i in seq_len(400)) compare_doc(document())

  # rbind_pages() of data frames read from different documents of one schema.
  if (have_vctrs) for (i in seq_len(150)) {
    s <- schema(1)
    pages <- lapply(seq_len(sample(2:4, 1)), function(p) suppressWarnings(jsonlite::fromJSON(records(s, sample(1:3, 1)))))
    pages <- pages[vapply(pages, is.data.frame, NA)]
    if (!agree(outcome(rbind_pages(pages)), outcome(jsonlite::rbind_pages(pages)))) {
      note("rbind_pages() of pages", paste(vapply(pages, function(p) paste(deparse(p), collapse = ""), ""), collapse = " | "))
    }
  }

  # stream_in() with the options that jsonlite passes on, for lines that are
  # records (jsonlite makes a data frame of other lines).
  for (i in seq_len(60)) {
    s <- schema(1)
    lines <- replicate(sample(1:4, 1), record(s))
    for (k in which(!flags$bigint)) {
      f <- flags[k, ]
      g <- outcome(stream_in(textConnection(lines), simplifyVector = f$sv, simplifyDataFrame = f$sdf,
                             simplifyMatrix = f$sm, flatten = f$flatten))
      j <- outcome(jsonlite::stream_in(textConnection(lines), simplifyVector = f$sv, simplifyDataFrame = f$sdf,
                                       simplifyMatrix = f$sm, flatten = f$flatten, verbose = FALSE))
      # jsonlite applies as.data.frame() to lines that do not form a data frame.
      if (!is.data.frame(g) && is.data.frame(j)) next
      if (!agree(g, j)) {
        note(sprintf("stream_in(sv = %s, sdf = %s, sm = %s, flatten = %s)", f$sv, f$sdf, f$sm, f$flatten),
             paste(lines, collapse = "\\n"))
        break
      }
    }
  }
  if (length(differences)) {
    failures <- c(failures, paste(length(differences), "difference(s) from jsonlite:"),
                  utils::head(unique(differences), 30))
  }
}

## ---- optional: under gctorture ------------------------------------------------------------
# The paths that are new in the reader: large integers as strings in vectors,
# data frames, matrices and arrays; bytes from a binary connection; data
# frames without simplifyVector; and flattening.
if (nzchar(Sys.getenv("GLAZELITE_TEST_GCTORTURE"))) {
  long <- strrep("L", 70)
  docs <- list(
    big_vector = paste0("[", paste(c(sprintf("9007199254740%d", 993:999), "0.5", "7"), collapse = ", "), "]"),
    big_frame = paste0("[", paste(sprintf('{"a": 900719925474%d, "s": "%s%d", "b": [1, 9007199254740993]}', 1001:1030, long, 1:30), collapse = ", "), "]"),
    big_matrix = paste0("[", paste(sprintf("[1, 900719925474%d, 2.5]", 1001:1030), collapse = ", "), "]"),
    beyond_double = paste0("[", paste(sprintf('{"a": 1e40%d, "b": [1e-40%d, 2.5], "s": "%s%d"}', 0:9, 0:9, long, 1:10), collapse = ", "), "]"),
    bom = paste0("\ufeff[", paste(sprintf('{"s": "%s%d"}', long, 1:20), collapse = ", "), "]"),
    big_array = paste0("[", paste(rep("[[1, 9007199254740993], [3, 4]]", 12), collapse = ", "), "]"),
    row_names = paste0("[", paste(sprintf('{"_row": %s, "s": "%s%d"}', c(sprintf('"%s%d"', long, c(1:10, 1:10)), rep("null", 5)), long, 1:25), collapse = ", "), "]"),
    frame_without_vector = paste0("[", paste(sprintf('{"id": %d, "s": "%s%d", "p": {"x": [%d, 2]}}', 1:30, long, 1:30, 1:30), collapse = ", "), "]")
  )
  read <- list(
    function(d) suppressWarnings(fromJSON(d, bigint_as_char = TRUE)),
    function(d) suppressWarnings(fromJSON(d, simplifyVector = FALSE, simplifyDataFrame = TRUE, bigint_as_char = TRUE)),
    function(d) {
      con <- rawConnection(charToRaw(d))
      on.exit(close(con))
      suppressWarnings(fromJSON(con, flatten = TRUE, bigint_as_char = TRUE))
    },
    function(d) suppressWarnings(parse_json(d, bigint_as_char = TRUE))
  )
  for (name in names(docs)) {
    for (r in seq_along(read)) {
      invisible(gctorture2(step = 1L))
      got <- try(read[[r]](docs[[name]]), silent = TRUE)
      invisible(gctorture2(step = 0L))
      junk <- lapply(1:3000, function(i) paste0(strrep(sample(letters, 1), sample(1:120, 1)), i))
      check(identical(got, read[[r]](docs[[name]])), paste("gctorture:", name, "read in way", r))
    }
  }
  pages <- list(fromJSON(docs$frame_without_vector), fromJSON('[{"id": 31, "q": [1]}]'))
  invisible(gctorture2(step = 1L))
  got <- try(list(flatten(pages[[1]]), rbind_pages(pages)), silent = TRUE)
  invisible(gctorture2(step = 0L))
  check(identical(got, list(flatten(pages[[1]]), rbind_pages(pages))), "gctorture: flatten() and rbind_pages()")
}

if (length(failures)) {
  cat(failures, sep = "\n")
  stop(length(failures), " failure(s), listed above", call. = FALSE)
}
