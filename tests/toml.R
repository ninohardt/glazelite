# fromTOML(), readTOML(), toTOML() and writeTOML(). The public TOML test suite
# is run by hand with tools/toml-test.R; this script checks what that suite
# cannot: the R objects that come out, the errors, and the text that is
# written.
library(glazelite)
# Nothing to test where the package was built without its reader and writer;
# tests/availability.R covers that build.
if (!glazelite_available()) quit(save = "no", status = 0)

problems <- character()
check <- function(ok, what) {
  passed <- tryCatch(isTRUE(ok), error = function(e) FALSE)
  if (!passed) problems <<- c(problems, what)
}
# The error message, or "" when there is no error.
message_of <- function(expr) tryCatch({ expr; "" }, error = conditionMessage)
day <- function(x) as.Date(x)
utc <- function(x) as.POSIXct(x, tz = "UTC", format = "%Y-%m-%d %H:%M:%OS")

## ---- a document gives what fromJSON() gives for the same data ---------------
same <- list(
  scalars = c('i = 1\nf = 1.5\nwhole = 1.0\ns = "x"\nt = true\nhex = 0x10\nsep = 1_000\nexp = 1e2',
              '{"i":1,"f":1.5,"whole":1.0,"s":"x","t":true,"hex":16,"sep":1000,"exp":100.0}'),
  arrays = c('i = [1, 2]\nf = [1.5, 2.0]\nm = [1, 2.5]\ns = ["a", "b"]\nmix = [1, "a"]\nnone = []',
             '{"i":[1,2],"f":[1.5,2.0],"m":[1,2.5],"s":["a","b"],"mix":[1,"a"],"none":[]}'),
  matrix = c('m = [[1, 2], [3, 4]]\nragged = [[1], [2, 3]]',
             '{"m":[[1,2],[3,4]],"ragged":[[1],[2,3]]}'),
  tables = c('top = 1\n[a]\nx = 1\n[a.b]\ny = "z"\n[c]\n[d]\nq.r.s = true',
             '{"top":1,"a":{"x":1,"b":{"y":"z"}},"c":{},"d":{"q":{"r":{"s":true}}}}'),
  records = c('[[r]]\nid = 1\nname = "a"\n[[r]]\nid = 2\nname = "b"\nextra = 0.5\n[[r]]\nid = 3',
              '{"r":[{"id":1,"name":"a"},{"id":2,"name":"b","extra":0.5},{"id":3}]}'),
  nested_records = c('[[r]]\nid = 1\n[r.pos]\nx = 1.5\ny = 2.5\n[[r]]\nid = 2\n[r.pos]\nx = 3.5\ny = 4.5',
                     '{"r":[{"id":1,"pos":{"x":1.5,"y":2.5}},{"id":2,"pos":{"x":3.5,"y":4.5}}]}'),
  inline = c('p = { x = 1, y = [1, 2], z = { w = "v" } }\nlist = [{ a = 1 }, { a = 2 }]',
             '{"p":{"x":1,"y":[1,2],"z":{"w":"v"}},"list":[{"a":1},{"a":2}]}'),
  strings = c('a = "tab\\there"\nb = \'C:\\path\'\nc = """\nfirst\nsecond"""\nd = "\\u00e9\\U0001F600"\n"key with space" = 1\n"" = 2',
              '{"a":"tab\\there","b":"C:\\\\path","c":"first\\nsecond","d":"\\u00e9\\ud83d\\ude00","key with space":1,"":2}'),
  big = c('a = 9223372036854775807\nb = 2147483648\nc = 2147483647\nd = -2147483648\ne = -2147483647',
          '{"a":9223372036854775807,"b":2147483648,"c":2147483647,"d":-2147483648,"e":-2147483647}'),
  empty = c("", "{}"),
  comments = c("# only a comment\n\n  # and another\n", "{}")
)
for (name in names(same)) {
  toml <- same[[name]][1L]
  json <- same[[name]][2L]
  check(identical(fromTOML(toml), fromJSON(json)), paste("differs from fromJSON():", name))
  check(identical(fromTOML(toml, simplifyVector = FALSE), fromJSON(json, simplifyVector = FALSE)),
        paste("differs from fromJSON() with simplifyVector = FALSE:", name))
  check(identical(fromTOML(toml, simplifyDataFrame = FALSE, simplifyMatrix = FALSE),
                  fromJSON(json, simplifyDataFrame = FALSE, simplifyMatrix = FALSE)),
        paste("differs from fromJSON() without data frames and matrices:", name))
  check(identical(fromTOML(toml, nestedDataFrame = FALSE), fromJSON(json, nestedDataFrame = FALSE)),
        paste("differs from fromJSON() with nestedDataFrame = FALSE:", name))
}
x <- fromTOML(same$scalars[1L])
check(is.integer(x$i) && is.double(x$whole) && is.double(x$exp) && is.integer(x$hex),
      "integers and floats do not keep their types")
check(is.data.frame(fromTOML(same$records[1L])$r), "an array of tables is not a data frame")

## ---- dates and times ----------------------------------------------------------
x <- fromTOML('
d = 1979-05-27
z = 1979-05-27T07:32:00Z
o = 1979-05-27T00:32:00-07:00
p = 1979-05-27T13:02:00+05:30
l = 1979-05-27T07:32:00
sp = 1979-05-27 07:32:00Z
low = 1979-05-27t07:32:00z
frac = 1979-05-27T07:32:00.5Z
nosec = 1979-05-27T07:32Z
clock = 07:32:00
old = 1900-03-01
leap = 2000-02-29
far = 9999-12-31T23:59:59Z
zero = 0000-01-01
')
check(identical(x$d, day("1979-05-27")), "a date is not a Date")
check(identical(x$z, utc("1979-05-27 07:32:00")), "a date with a time and Z is not POSIXct in UTC")
check(identical(attr(x$z, "tzone"), "UTC"), "the time zone of a date with a time is not UTC")
for (name in c("o", "p", "l", "sp", "low", "nosec")) {
  check(identical(x[[name]], x$z), paste("date with a time, form", name, "is another instant"))
}
check(isTRUE(all.equal(as.numeric(x$frac) - as.numeric(x$z), 0.5)), "fraction of a second is lost")
check(identical(x$clock, "07:32:00"), "a time of day is not a string")
check(identical(x$old, day("1900-03-01")) && identical(x$leap, day("2000-02-29")), "dates before 1970 or leap days")
check(identical(as.numeric(x$far), 253402300799) && identical(as.numeric(x$zero), -719528), "the first and last year")

x <- fromTOML('
days = [1979-05-27, 2000-02-29]
times = [1979-05-27T07:32:00Z, 1979-05-27T08:32:00]
both = [1979-05-27, 1979-05-27T07:32:00Z]
text = [1979-05-27, "x"]
number = [1979-05-27, 1]
grid = [[1979-05-27, 1979-05-28], [1980-01-01, 1980-01-02]]
clocks = [07:32:00, 08:00:00]
')
check(identical(x$days, day(c("1979-05-27", "2000-02-29"))), "an array of dates is not a Date vector")
check(identical(x$times, utc(c("1979-05-27 07:32:00", "1979-05-27 08:32:00"))), "an array of dates with times")
check(identical(x$both, c("1979-05-27", "1979-05-27T07:32:00Z")), "dates mixed with dates with a time are not strings")
check(identical(x$text, c("1979-05-27", "x")), "dates mixed with strings are not strings")
check(identical(x$number, list(day("1979-05-27"), 1L)), "a date next to a number")
check(identical(x$grid, list(day(c("1979-05-27", "1979-05-28")), day(c("1980-01-01", "1980-01-02")))),
      "an array of arrays of dates is not a list of Date vectors")
check(identical(x$clocks, c("07:32:00", "08:00:00")), "an array of times of day")
x <- fromTOML('[[e]]\nname = "a"\nday = 2026-12-14\nat = 2026-12-14T10:00:00Z\n[[e]]\nname = "b"\n[[e]]\nname = "c"\nday = 2026-12-16\nat = 2026-12-16T10:00:00+01:00')$e
check(is.data.frame(x) && identical(x$day, day(c("2026-12-14", NA, "2026-12-16"))) &&
        identical(x$at, utc(c("2026-12-14 10:00:00", NA, "2026-12-16 09:00:00"))),
      "dates in the columns of a data frame")
x <- fromTOML('d = [1979-05-27, 2000-02-29]', simplifyVector = FALSE)
check(identical(x, list(d = list(day("1979-05-27"), day("2000-02-29")))), "dates with simplifyVector = FALSE")
# A date-like key, a date in a string and a date in a comment are no dates.
x <- fromTOML('1979-05-27 = 1 # 1979-05-27\ns = "1979-05-27"\n[2000-01-01]\nk = \'\'\'2000-01-01\'\'\'')
check(identical(x, list("1979-05-27" = 1L, s = "1979-05-27", "2000-01-01" = list(k = "2000-01-01"))),
      "something that only looks like a date is read as one")
# Strings that begin with the characters that mark dates internally.
x <- fromTOML('s = "\\u0001d3433\\u00011979-05-27"\nt = "\\u0002x"\nd = 1979-05-27')
check(identical(x, list(s = "\001d3433\0011979-05-27", t = "\002x", d = day("1979-05-27"))),
      "a string that begins with a control character is taken for a date")
check(identical(fromTOML('s = "\\u0001d3433\\u00011979-05-27"')$s, "\001d3433\0011979-05-27"),
      "a string that begins with a control character, in a document without dates")
for (bad in c("1979-02-30", "1979-13-01", "1979-00-10", "1979-05-00", "1979-5-27", "79-05-27", "1900-02-29",
              "1979-05-27T24:00:00Z", "1979-05-27T07:60:00Z", "1979-05-27T07:32:61Z", "1979-05-27T07:32:00+24:00",
              "1979-05-27T07:32:00+0530", "1979-05-27T", "1979-05-27T07", "1979-05-27T07:32:00.Z", "1979-05-27x",
              "1979-05-27 07:32:00 08:00", "07:32:0", "25:00:00", "7:32:00", "10000-01-01")) {
  check(grepl("line 2", message_of(fromTOML(paste0("a = 1\nb = ", bad))), fixed = TRUE),
        paste("invalid date or time is accepted or its line is not named:", bad))
}

## ---- inf and nan ---------------------------------------------------------------
x <- fromTOML('a = inf\nb = -inf\nc = nan\nd = +inf\nv = [1.5, inf, -inf, nan]\nw = [1, inf]\nm = [[1.0, inf], [nan, 2.0]]\n[[r]]\nx = 1.5\n[[r]]\nx = inf\n[[r]]\nx = nan')
check(identical(x$a, Inf) && identical(x$b, -Inf) && is.nan(x$c) && !is.na(x$c + 0) == FALSE && identical(x$d, Inf),
      "inf and nan as single values")
check(identical(x$v[1:3], c(1.5, Inf, -Inf)) && is.nan(x$v[4L]) && identical(x$w, c(1, Inf)), "inf and nan in arrays")
check(is.matrix(x$m) && identical(x$m[1L, ], c(1, Inf)) && is.nan(x$m[2L, 1L]), "inf and nan in a matrix")
check(is.data.frame(x$r) && identical(x$r$x[1:2], c(1.5, Inf)) && is.nan(x$r$x[3L]), "inf and nan in a data frame")
check(identical(fromTOML('v = [inf, 1.5]\n[[r]]\nx = inf\nn = 1\n[[r]]\nx = 2.5\nn = 2'),
                list(v = c(Inf, 1.5), r = data.frame(x = c(Inf, 2.5), n = 1:2))), "inf as the first value")
check(identical(fromTOML('v = [1.5, inf]', simplifyVector = FALSE), list(v = list(1.5, Inf))), "inf with simplifyVector = FALSE")
# The JSON functions must not have learned these values.
for (text in c("-I", "[-N]", "[1.5,-J]", '{"a":-I}', '[{"a":1.5},{"a":-N}]')) {
  check(nzchar(message_of(fromJSON(text))) && !validate(text), paste("fromJSON() or validate() accepts", text))
}

## ---- forms of input ------------------------------------------------------------
doc <- 'title = "caf\u00e9 \u65e5\u672c"\n"\u65e5" = 1\nn = [1, 2]\n'
expected <- list(title = "caf\u00e9 \u65e5\u672c", "\u65e5" = 1L, n = 1:2)
check(identical(fromTOML(doc), expected), "text that is not ASCII")
check(identical(Encoding(fromTOML(doc)$title), "UTF-8"), "strings are not marked as UTF-8")
check(identical(fromTOML(strsplit(doc, "\n", fixed = TRUE)[[1L]]), expected), "one element for each line")
check(identical(fromTOML(paste0("\ufeff", doc)), expected), "a byte-order mark")
check(identical(fromTOML(gsub("\n", "\r\n", doc, fixed = TRUE)), expected), "CR LF line ends")
# A line end inside a multi-line string is "\n", whatever ends the lines of
# the file, so that a document gives the same value on every system.
multi <- 'a = """\none\ntwo"""\nb = \'\'\'\none\ntwo\'\'\'\nc = \'\'\'one\n\'\'\'\'\nd = """one\\\n   two\nthree"""\ne = "x"\n'
check(identical(fromTOML(multi), list(a = "one\ntwo", b = "one\ntwo", c = "one\n'", d = "onetwo\nthree", e = "x")), "multi-line strings")
check(identical(fromTOML(gsub("\n", "\r\n", multi, fixed = TRUE)), fromTOML(multi)), "CR LF inside multi-line strings is not read as a line feed")
check(startsWith(message_of(fromTOML(paste0(gsub("\n", "\r\n", multi, fixed = TRUE), "f = @"))), "invalid TOML at line 13:"),
      "line number after CR LF in multi-line strings")
check(nzchar(message_of(fromTOML('a = """one\rtwo"""'))), "a carriage return alone in a multi-line string is accepted")
latin <- iconv('s = "caf\u00e9"', "UTF-8", "latin1")
check(identical(Encoding(latin), "latin1") && identical(fromTOML(latin), list(s = "caf\u00e9")), "text marked as Latin-1")
path <- tempfile(fileext = ".toml")
writeBin(charToRaw(enc2utf8(doc)), path)
check(identical(readTOML(path), expected), "readTOML() differs from fromTOML()")
check(identical(readTOML(path, simplifyVector = FALSE), fromTOML(doc, simplifyVector = FALSE)), "readTOML() passes its arguments on")
writeBin(c(as.raw(c(0xef, 0xbb, 0xbf)), charToRaw(enc2utf8(doc))), path)
check(identical(readTOML(path), expected), "readTOML() of a file with a byte-order mark")
invisible(writeBin(raw(0), path))
check(identical(readTOML(path), fromJSON("{}")), "readTOML() of an empty file")
writeBin(c(charToRaw('a = "'), as.raw(0xe9), charToRaw('"\n')), path)
check(grepl("UTF-8", message_of(readTOML(path)), fixed = TRUE), "a file that is not UTF-8 is read")
writeBin(c(charToRaw("a = 1\nb = \""), as.raw(0), charToRaw("\"\n")), path)
check(nzchar(message_of(readTOML(path))), "a file with a NUL byte is read")
unlink(path)
check(grepl("cannot open", message_of(readTOML(path)), fixed = TRUE), "error for a missing file")
check(grepl("cannot open", message_of(readTOML(tempdir())), fixed = TRUE), "error for a directory")
for (bad in list(NA_character_, 1, NULL, character(), c("a = 1", NA), list("a = 1"))) {
  check(grepl("txt must be", message_of(fromTOML(bad)), fixed = TRUE), "an invalid txt is accepted")
}
check(nzchar(message_of(fromTOML("a = 1", simplifyVector = NA))), "simplifyVector = NA is accepted")
check(nzchar(message_of(fromTOML("a = 1", simplifyVector = "yes"))), "a simplifyVector that is no logical is accepted")
bytes <- 'a = "\xe9"'
Encoding(bytes) <- "bytes"
check(grepl("bytes", message_of(fromTOML(bytes)), fixed = TRUE), "text marked as bytes is accepted")
# A file path is not read by fromTOML(): the path is no TOML.
check(nzchar(message_of(fromTOML(path))), "fromTOML() takes a path for text")

## ---- errors name the line -----------------------------------------------------
bad <- list(
  "two statements on a line" = c("a = 1\nb = 2 c = 3", 2),
  "statement after a table name" = c("[t] a = 1", 1),
  "duplicate key" = c("a = 1\n\na = 2", 3),
  "duplicate table" = c("[t]\na = 1\n[t]\nb = 2", 3),
  "key that is a table and a value" = c("a.b = 1\na = 2", 2),
  "missing value" = c("a = 1\nb =", 2),
  "missing key" = c("a = 1\n\n= 2", 3),
  "no equals sign" = c("a = 1\nb", 2),
  "array not closed" = c("a = [1, 2", 1),
  "inline table not closed" = c("a = 1\nx = {a = 1", 2),
  "string not closed" = c('a = "abc', 1),
  "multi-line string not closed" = c('a = 1\nb = """abc\n\n', 2),
  "leading zero" = c("a = 1\nb = 01", 2),
  "unknown word" = c("a = 1\n\n\nb = tru", 4),
  "bare carriage return" = c("a = 1\r b = 2", 1),
  "bare key that is not ASCII" = c("a = 1\ncaf\u00e9 = 2", 2),
  "after an inline table over several lines" = c("a = {\n  x = 1\n}\nb = @", 4),
  "after a multi-line string" = c('a = """\n\n"""\nb = @', 4),
  "after an array over several lines" = c("a = [\n1,\n2,\n]\nb = @", 5),
  "unknown escape" = c('a = "\\q"', 1),
  "empty table name" = c("a = 1\n[]", 2),
  "array of tables not closed" = c("[[t]\na = 1", 1)
)
for (name in names(bad)) {
  got <- message_of(fromTOML(bad[[name]][1L]))
  check(startsWith(got, paste0("invalid TOML at line ", bad[[name]][2L], ":")),
        sprintf("%s: expected an error at line %s, got '%s'", name, bad[[name]][2L], got))
}
check(grepl("U+0000", message_of(fromTOML('a = "x\\u0000y"')), fixed = TRUE), "a string with U+0000 is read")
check(grepl("U+0000", message_of(fromTOML('"k\\u0000" = 1')), fixed = TRUE), "a key with U+0000 is read")

## ---- TOML 1.1 and forms that the bundled Glaze does not take as they are -------
x <- fromTOML('a = """"quoted""""\nb = """x"""""\nc = \'\'\'\'single\'\'\'\'\nd = \'\'\'y"\\\'\'\'\'\'\ne = """\\\n   joined"""\nf = \'\'\'\nfirst line dropped\'\'\'')
check(identical(x, list(a = '"quoted"', b = 'x""', c = "'single'", d = "y\"\\''", e = "joined", f = "first line dropped")),
      "quotes next to the end of a multi-line string")
check(identical(fromTOML('a = "\\x41\\xe9\\xC3\\xa9"')$a, "A\u00e9\u00c3\u00a9"), "the escape \\x gives a byte and not a character")
x <- fromTOML('t = {\n  a = 1, # first\n  b = [1,\n    2]\n  ,\n  c = { d = "e"\n  },\n}\nafter = true')
check(identical(x, list(t = list(a = 1L, b = 1:2, c = list(d = "e")), after = TRUE)), "line ends and a trailing comma in an inline table")
check(identical(fromTOML("a = [1, 2,]\nb = [\n  # none\n]")$a, 1:2), "a trailing comma and a comment in an array")

## ---- size and depth -------------------------------------------------------------
n <- 3000L
toml <- paste0("[[r]]\nid = ", seq_len(n), "\nname = \"n", seq_len(n), "\"\nwhen = 2026-12-14\nx = ", seq_len(n) / 8, collapse = "\n")
x <- fromTOML(toml)$r
check(identical(x, data.frame(id = seq_len(n), name = paste0("n", seq_len(n)), when = rep(day("2026-12-14"), n), x = seq_len(n) / 8)),
      "a document with 3000 records")
long <- strrep("0123456789", 20000L)
check(identical(fromTOML(paste0('s = "', long, '"'))$s, long), "a string of 200000 characters")
many <- paste0("k", seq_len(5000L), " = ", seq_len(5000L), collapse = "\n")
check(identical(unlist(fromTOML(many), use.names = FALSE), seq_len(5000L)), "5000 keys")
deep <- function(n) fromTOML(paste0("a = ", strrep("[", n), "1", strrep("]", n)))
check(is.list(deep(100L)), "100 nested arrays are not read")
for (n in c(300L, 401L, 100000L)) check(grepl("invalid TOML", message_of(deep(n)), fixed = TRUE), paste(n, "nested arrays: no error"))
check(grepl("invalid TOML", message_of(fromTOML(paste0("a = ", strrep("{b = ", 5000L), "1", strrep("}", 5000L)))), fixed = TRUE),
      "5000 nested inline tables: no error")
check(grepl("invalid TOML", message_of(fromTOML(paste0(paste(rep("a", 100000L), collapse = "."), " = 1"))), fixed = TRUE),
      "a key with 100000 parts: no error")

## ---- toTOML(): layout ---------------------------------------------------------
text <- function(x, ...) unclass(toTOML(x, ...))
# Plain values, then sections in their order; a table without plain values of
# its own gets no header.
x <- list(title = "Example", n = 1L, ratio = 0.5, on = TRUE, tags = c("a", "b"),
          server = list(host = "localhost", ports = c(8001L, 8002L), limits = list(cpu = 4L)),
          only = list(sub = list(k = "v")),
          user = data.frame(name = c("Ann", "Bob"), admin = c(TRUE, FALSE)))
check(identical(text(x), paste0(
  'title = "Example"\nn = 1\nratio = 0.5\non = true\ntags = ["a", "b"]\n',
  '\n[server]\nhost = "localhost"\nports = [8001, 8002]\n',
  '\n[server.limits]\ncpu = 4\n',
  '\n[only.sub]\nk = "v"\n',
  '\n[[user]]\nname = "Ann"\nadmin = true\n',
  '\n[[user]]\nname = "Bob"\nadmin = false\n')), "layout with sections")
check(identical(fromTOML(toTOML(x)), x), "the list with sections is not read back as it was")
# A table or a data frame that a plain value follows keeps its place.
x <- list(a = list(x = 1L, deep = list(y = "z"), none = structure(list(), names = character())),
          rows = data.frame(id = 1:2, s = c("u", "v")), last = 2L, tail = list(k = 1L))
check(identical(text(x), paste0(
  'a.x = 1\na.deep.y = "z"\na.none = {}\n',
  'rows = [\n  { id = 1, s = "u" },\n  { id = 2, s = "v" },\n]\n',
  'last = 2\n\n[tail]\nk = 1\n')), "layout with dotted keys and inline tables")
check(identical(fromTOML(toTOML(x)), x), "the list with dotted keys is not read back as it was")
check(identical(names(fromTOML(toTOML(list(z = list(a = 1L), y = 1L, x = list(b = 2L), w = 2L)))), c("z", "y", "x", "w")),
      "the order of the members is not kept")
# layout = "sections": the plain values of each table first, then its
# sections; the same values come back, the plain ones before the tables.
check(identical(text(x, layout = "sections"), paste0(
  'last = 2\n\n[a]\nx = 1\n\n[a.deep]\ny = "z"\n\n[a.none]\n',
  '\n[[rows]]\nid = 1\ns = "u"\n\n[[rows]]\nid = 2\ns = "v"\n',
  '\n[tail]\nk = 1\n')), "layout = \"sections\"")
check(identical(fromTOML(toTOML(x, layout = "sections")), x[c("last", "a", "rows", "tail")]), "layout = \"sections\" does not give the same values back")
y <- list(n = 1L, s = "x", v = 1:3, t = list(k = 1L, u = list(w = TRUE)), d = data.frame(a = 1:2))
check(identical(text(y, layout = "sections"), text(y)) && identical(text(y, layout = "ordered"), text(y)), "the two layouts differ for a list with its plain values first")
nested <- data.frame(a = 1:2)
nested$b <- data.frame(c = 3:4)
nested$e <- 5:6
check(identical(text(list(t = list(u = list(k = 1L), v = 2L), d = nested), layout = "sections"),
                '[t]\nv = 2\n\n[t.u]\nk = 1\n\n[[d]]\na = 1\ne = 5\n\n[d.b]\nc = 3\n\n[[d]]\na = 2\ne = 6\n\n[d.b]\nc = 4\n'),
      "layout = \"sections\" in nested tables and in the rows of a data frame")
check(nzchar(message_of(toTOML(list(a = 1L), layout = "other"))) && nzchar(message_of(toTOML(list(a = 1L), layout = NA))), "an invalid layout is accepted")
check(grepl("no missing value, and `t.v`", message_of(toTOML(list(t = list(v = NA), z = 1L), layout = "sections")), fixed = TRUE), "layout = \"sections\": the error for a missing value")
# Sections inside the rows of an array of tables.
x <- list(d = data.frame(id = 1:2))
x$d$pos <- data.frame(x = c(1.5, 2.5), y = c("u", "v"))
x$d$tags <- list(c("a", "b"), c("c", "d"))
x$d$kids <- list(data.frame(k = 1:2), data.frame(k = 3:4))
check(identical(text(x), paste0(
  '[[d]]\nid = 1\npos.x = 1.5\npos.y = "u"\ntags = ["a", "b"]\n\n[[d.kids]]\nk = 1\n\n[[d.kids]]\nk = 2\n',
  '\n[[d]]\nid = 2\npos.x = 2.5\npos.y = "v"\ntags = ["c", "d"]\n\n[[d.kids]]\nk = 3\n\n[[d.kids]]\nk = 4\n')),
  "layout of a data frame with a nested data frame and list columns")
check(identical(fromTOML(toTOML(x)), x), "a data frame with nested parts is not read back as it was")
check(identical(text(list()), "") && identical(text(structure(list(), names = character())), ""), "an empty list is not an empty document")
check(identical(text(list(a = list(), b = structure(list(), names = character()))), "a = []\n\n[b]\n"), "empty array and empty table")
check(identical(text(list(m = list(1L, "a", list(k = 1L), list(2L, list())), t = matrix(1:6, 2), r = array(1:8, c(2, 2, 2)))),
                'm = [1, "a", { k = 1 }, [2, []]]\nt = [[1, 3, 5], [2, 4, 6]]\nr = [[[1, 5], [3, 7]], [[2, 6], [4, 8]]]\n'),
      "mixed arrays, a matrix and an array of three dimensions")

## ---- toTOML(): keys and strings --------------------------------------------------
x <- list(1L, 2L, 3L, 4L, 5L, 6L, 7L, 8L, 9L)
names(x) <- c("bare_Key-1", "with space", "dot.ted", "", "caf\u00e9", "q\"uote", "back\\slash", "2026-12-14", "true")
check(identical(text(x), paste0('bare_Key-1 = 1\n"with space" = 2\n"dot.ted" = 3\n"" = 4\n"caf\u00e9" = 5\n"q\\"uote" = 6\n',
                                '"back\\\\slash" = 7\n2026-12-14 = 8\ntrue = 9\n')), "bare and quoted keys")
check(identical(fromTOML(toTOML(x)), x), "keys are not read back as they were")
check(identical(text(list("a.b" = list("c d" = list(e = 1L)))), '["a.b"."c d"]\ne = 1\n'), "quoted keys in the name of a section")
strings <- list(plain = "x", quote = "say \"hi\"", slash = "C:\\path", lines = "one\ntwo\r\nthree", tab = "a\tb",
                control = "\001\002\037", del = "\177", accent = "caf\u00e9 \u65e5\u672c", astral = "\U0001F600", empty = "",
                looks = "2026-12-14", number = "1", triple = "'''\"\"\"", hash = "# no comment", bs = "\b\f")
check(identical(fromTOML(toTOML(strings)), strings), "strings are not read back as they were")
check(identical(toupper(text(list(c = "\001\037\177", n = "a\nb"))), 'C = "\\U0001\\U001F\\U007F"\nN = "A\\NB"\n'), "control characters are not escaped")
latin <- iconv("caf\u00e9", "UTF-8", "latin1")
check(identical(text(list(s = latin)), 's = "caf\u00e9"\n') && identical(Encoding(text(list(s = latin))), "UTF-8"), "a Latin-1 string is not written as UTF-8")

## ---- toTOML(): numbers, dates, missing values ---------------------------------------
check(identical(text(list(i = 1L, d = 1, big = 1e22, small = 1.5e-7, neg = -2.5, zero = 0, max = .Machine$integer.max,
                          inf = Inf, ninf = -Inf, nan = NaN, v = c(1, Inf, NaN), l = c(TRUE, FALSE))),
                "i = 1\nd = 1.0\nbig = 1E22\nsmall = 1.5E-7\nneg = -2.5\nzero = 0.0\nmax = 2147483647\ninf = inf\nninf = -inf\nnan = nan\nv = [1.0, inf, nan]\nl = [true, false]\n"),
      "numbers")
x <- list(i = 1L, d = 1, big = 1e22, tiny = 5e-324, third = 1 / 3, huge = 1.7976931348623157e308, v = c(1, 2.5), w = c(1L, 2L), p = 2^53, n = -0.5)
check(identical(fromTOML(toTOML(x)), x), "integers and doubles do not keep their types and values")
check(identical(text(list(x = pi, y = 2), digits = 2), "x = 3.14\ny = 2.0\n"), "digits")
x <- list(d = as.Date("2026-12-14"), old = as.Date("1900-03-01"), days = as.Date("2026-12-14") + 0:1,
          t = as.POSIXct("2026-12-14 10:00:00", tz = "UTC"), frac = as.POSIXct(1797242400.5, tz = "UTC"),
          before = as.POSIXct(-0.25, tz = "UTC"), times = as.POSIXct(c(0, 86400), tz = "UTC"))
check(identical(text(x), paste0("d = 2026-12-14\nold = 1900-03-01\ndays = [2026-12-14, 2026-12-15]\nt = 2026-12-14T10:00:00Z\n",
                                "frac = 2026-12-14T10:00:00.5Z\nbefore = 1969-12-31T23:59:59.75Z\ntimes = [1970-01-01T00:00:00Z, 1970-01-02T00:00:00Z]\n")),
      "dates and times")
check(identical(fromTOML(toTOML(x)), x), "dates and times are not read back as they were")
# Another time zone: the same instant, written and read back in UTC.
there <- as.POSIXct("2026-12-14 10:00:00", tz = "America/New_York")
check(identical(text(list(t = there, lt = as.POSIXlt(there))), "t = 2026-12-14T15:00:00Z\nlt = 2026-12-14T15:00:00Z\n"), "a time in another zone")
check(identical(as.numeric(fromTOML(toTOML(list(t = there)))$t), as.numeric(there)), "a time in another zone is another instant after reading")
micro <- as.POSIXct(1797242400 + c(0.000001, 0.123456, 0.999999), tz = "UTC")
check(identical(text(list(t = micro)), "t = [2026-12-14T10:00:00.000001Z, 2026-12-14T10:00:00.123456Z, 2026-12-14T10:00:00.999999Z]\n"), "microseconds")
check(isTRUE(all.equal(as.numeric(fromTOML(toTOML(list(t = micro)))$t), as.numeric(micro), tolerance = 1e-15)), "microseconds after reading")
for (bad in list(list(d = structure(4e6, class = "Date")), list(d = structure(-8e5, class = "Date")), list(t = as.POSIXct(4e11, tz = "UTC")))) {
  check(grepl("years 0 to 9999", message_of(toTOML(bad)), fixed = TRUE), "a date outside the years 0 to 9999 is written")
}
# Missing values: an error that names the member, except in a data frame.
for (bad in list(list(a = NA), list(a = NA_character_), list(a = NA_integer_), list(a = NA_real_), list(a = c(1, NA)), list(a = c("x", NA)),
                 list(a = c(TRUE, NA)), list(a = as.Date(NA)), list(a = as.POSIXct(NA)), list(a = list(1L, NA)), list(a = factor(c("u", NA))),
                 list(a = NULL), list(a = list(1L, NULL)), list(a = list(1L, list(k = NULL))))) {
  check(grepl("no missing value, and `a`", message_of(toTOML(bad)), fixed = TRUE), "a missing value is written, or the error does not name it")
}
check(grepl("`t.inner.v`", message_of(toTOML(list(t = list(inner = list(v = c(1L, NA)))))), fixed = TRUE), "the error for a missing value names the wrong member")
check(grepl("`a.k`", message_of(toTOML(list(a = list(list(k = NULL))))), fixed = TRUE), "the error for NULL in an array of tables names the wrong member")
df <- data.frame(id = 1:4, name = c("a", NA, "c", "d"), score = c(1.5, NA, Inf, NaN), ok = c(TRUE, FALSE, NA, TRUE),
                 day = as.Date("2026-12-14") + c(0, 1, NA, 3), at = as.POSIXct(c(1797242400, NA, 1797242400.5, 0), tz = "UTC"))
check(identical(text(list(d = df[2:3, ])), "[[d]]\nid = 2\nok = false\nday = 2026-12-15\n\n[[d]]\nid = 3\nname = \"c\"\nscore = inf\nat = 2026-12-14T10:00:00.5Z\n"),
      "missing cells of a data frame are not left out, or inf is")
check(identical(fromTOML(toTOML(list(d = df))), list(d = df)), "a data frame with missing cells is not read back as it was")
# Rows without a key: NULL in a list column, NA in a nested data frame.
toml <- '[[d]]\nid = 1\ntags = ["a", "b"]\npos.x = 1\n\n[[d]]\nid = 2\n\n[[d]]\nid = 3\ntags = ["c", "d"]\npos.x = 3\n'
x <- fromTOML(toml)
check(is.null(x$d$tags[[2]]) && identical(x$d$pos$x, c(1L, NA, 3L)), "rows without a key are not read as NULL and NA")
check(identical(fromTOML(toTOML(x)), x), "a data frame whose rows lack a key is not read back as it was")
check(!grepl("tags", strsplit(text(x), "\n\n", fixed = TRUE)[[1]][2], fixed = TRUE), "a NULL cell of a list column is written")
big <- data.frame(id = 1:2000, name = paste0("n", 1:2000), x = (1:2000) / 8, day = as.Date("2026-12-14") + 1:2000, ok = rep(c(TRUE, FALSE), 1000))
check(identical(fromTOML(toTOML(list(r = big, m = matrix((1:6) / 2, 2), s = c("a", "b")))), list(r = big, m = matrix((1:6) / 2, 2), s = c("a", "b"))),
      "a data frame of 2000 rows, a matrix and a vector are not read back as they were")
check(identical(fromTOML(toTOML(list(f = factor(c("u", "v", "u"))))), list(f = c("u", "v", "u"))), "a factor is not written as its labels")

## ---- toTOML(): arguments and errors ------------------------------------------------
check(identical(text(list(a = 1L, b = "x", c = 1:2, d = I(1L), e = I("x"))), 'a = 1\nb = "x"\nc = [1, 2]\nd = [1]\ne = ["x"]\n'), "auto_unbox = TRUE and I()")
check(identical(text(list(a = 1L, b = "x", c = unbox(2L)), auto_unbox = FALSE), 'a = [1]\nb = ["x"]\nc = 2\n'), "auto_unbox = FALSE and unbox()")
for (bad in list(1:3, "a = 1", list(1L, 2L), data.frame(a = 1), NULL, list(list(a = 1L)), character(), c(a = 1), NA)) {
  check(grepl("must be a named list", message_of(toTOML(bad)), fixed = TRUE), "something that is no named list is written")
}
check(grepl("occurs twice in the list", message_of(toTOML(list(a = 1L, a = 2L))), fixed = TRUE), "a name that occurs twice is written")
check(grepl("occurs twice in `t.u`", message_of(toTOML(list(t = list(u = list(k = 1L, k = 2L), z = 1L)))), fixed = TRUE), "a name that occurs twice in a table with dotted keys")
check(grepl("occurs twice", message_of(toTOML(list(a = list(list(k = 1L, k = 2L), 1L)))), fixed = TRUE), "a name that occurs twice in an inline table")
for (bad in list(list(f = function() 1), list(x = 1i), list(r = as.raw(1)), list(e = new.env()))) check(nzchar(message_of(toTOML(bad))), "an unsupported type is written")
broken <- "caf\xe9"
Encoding(broken) <- "UTF-8"
check(grepl("not valid UTF-8", message_of(toTOML(list(a = 1L, b = broken))), fixed = TRUE), "a string that is not valid UTF-8 is written")
check(grepl("not valid UTF-8", message_of(toTOML(structure(list(1L), names = broken))), fixed = TRUE), "a name that is not valid UTF-8 is written")
Encoding(broken) <- "bytes"
check(grepl("bytes", message_of(toTOML(list(b = broken))), fixed = TRUE), "a string marked as bytes is written")
check(identical(text(list(a = 1L, 2L)), 'a = 1\n"" = 2\n') && grepl("occurs twice", message_of(toTOML(list(1L, a = 2L, 3L))), fixed = TRUE), "members without a name")
check(identical(text(list(j = toJSON(list(x = 1L)), n = noquote("x"))), 'j = "{\\"x\\":[1]}"\nn = "x"\n'), "JSON text and noquote are not written as strings")
check(nzchar(message_of(toTOML(list(a = 1L), auto_unbox = NA))) && nzchar(message_of(toTOML(list(a = 1), digits = "x"))), "invalid arguments are accepted")
check(identical(fromTOML(toTOML(list(a = list(b = list(c = list(d = list(e = 1L))))))), list(a = list(b = list(c = list(d = list(e = 1L)))))), "five nested tables")
deep <- list(v = 1L)
for (i in 1:2300) deep <- list(a = deep)
check(nzchar(message_of(toTOML(deep))), "2300 nested tables are written")
out <- toTOML(list(a = 1L, t = list(b = "x")))
check(inherits(out, "glazelite_toml") && identical(utils::capture.output(print(out)), c("a = 1", "", "[t]", "b = \"x\"")), "class and print method")
check(identical(fromTOML(out), list(a = 1L, t = list(b = "x"))), "fromTOML() does not take what toTOML() returns")

## ---- writeTOML() -------------------------------------------------------------------
path <- tempfile(fileext = ".toml")
x <- list(title = "caf\u00e9", v = 1:3, t = list(day = as.Date("2026-12-14")), d = data.frame(a = 1:2, b = c("x", "y")))
back <- withVisible(writeTOML(x, path))
check(identical(back$value, path) && !back$visible, "writeTOML() does not return the path invisibly")
bytes <- readBin(path, "raw", file.size(path))
check(identical(bytes, charToRaw(enc2utf8(text(x)))) && !any(bytes == as.raw(13L)), "the file is not the text of toTOML() with line feeds")
check(identical(readTOML(path), x), "readTOML() of a written file")
check(nzchar(message_of(writeTOML(list(a = NA), path))) && identical(readTOML(path), x), "a failed write changes the file")
writeTOML(list(a = 1L), path, auto_unbox = FALSE)
check(identical(readLines(path), "a = [1]"), "writeTOML() does not pass its arguments on")
writeTOML(list(t = list(k = 1L), v = 2L), path, layout = "sections")
check(identical(readLines(path), c("v = 2", "", "[t]", "k = 1")), "writeTOML() does not pass layout on")
check(length(list.files(dirname(path), pattern = paste0("^\\.", basename(path)), all.files = TRUE)) == 0L, "a temporary file is left behind")
unlink(path)
check(nzchar(message_of(suppressWarnings(writeTOML(list(a = 1L), file.path(tempdir(), "no-such-folder", "x.toml"))))), "writing into a missing folder is no error")

## ---- write and read back: random lists ---------------------------------------------
# Lists in the form fromTOML(simplifyVector = FALSE) returns must come back
# identical, whatever their keys, strings and nesting.
set.seed(20261214)
parts <- c("a", "b", "key", "A-b_c", "with space", "dot.ted", "caf\u00e9", "\u65e5\u672c", "q\"uote", "back\\slash", "tab\there",
           "new\nline", "#", "=", "[x]", "{y}", "'", "1", "true", "inf", "2026-12-14", "\U0001F600", "\001", "\177", "", " ")
r_string <- function() paste(sample(parts, sample(0:3, 1L), TRUE), collapse = sample(c("", " ", "\n", "\"\"\"", "'''"), 1L))
r_key <- function() paste(sample(parts, sample(1:2, 1L)), collapse = "")
r_scalar <- function() switch(sample(7L, 1L),
  sample(c(0L, -1L, .Machine$integer.max, sample(1000000L, 1L)), 1L),
  sample(c(0, -1.5, 1e22, 1.5e-7, 1 / 3, 2^53, 5e-324, Inf, -Inf, NaN, 100, runif(1L) * 1e6), 1L),
  r_string(), runif(1L) < 0.5,
  structure(sample(c(-719528, -1, 0, 20801, 2932896), 1L), class = "Date"),
  structure(sample(c(-62167219200, -0.125, 0, 1797242400.5, 253402300799), 1L), class = c("POSIXct", "POSIXt"), tzone = "UTC"),
  r_string())
r_table <- function(depth) {
  keys <- unique(vapply(seq_len(sample(0:5, 1L)), function(i) r_key(), ""))
  out <- lapply(keys, function(key) r_value(depth + 1L))
  names(out) <- keys
  if (length(out)) out else structure(list(), names = character())
}
r_array <- function(depth) {
  kind <- sample(4L, 1L)
  lapply(seq_len(sample(0:4, 1L)), function(i) {
    switch(kind, r_scalar(), r_table(depth + 1L), r_value(depth + 1L), if (depth < 4L) r_array(depth + 1L) else r_scalar())
  })
}
r_value <- function(depth) {
  if (depth > 4L) return(r_scalar())
  switch(sample(c(1L, 1L, 1L, 2L, 3L, 3L), 1L), r_scalar(), r_table(depth), r_array(depth))
}
# Whether two lists hold the same members, in whatever order the named ones are.
same_values <- function(x, y) {
  if (!is.list(x) || !is.list(y)) return(identical(x, y))
  if (length(x) != length(y) || is.null(names(x)) != is.null(names(y))) return(FALSE)
  at <- if (is.null(names(x))) seq_along(x) else match(names(x), names(y))
  !anyNA(at) && all(vapply(seq_along(x), function(i) same_values(x[[i]], y[[at[i]]]), NA))
}
for (i in 1:400) {
  x <- r_table(0L)
  toml <- tryCatch(toTOML(x), error = function(e) NULL)
  back <- if (is.null(toml)) NULL else tryCatch(fromTOML(toml, simplifyVector = FALSE), error = function(e) NULL)
  check(identical(back, x), "a random list is not read back as it was written")
  check(is.null(toml) || is.list(tryCatch(fromTOML(toml), error = function(e) NULL)), "the text of a random list is not read with the default arguments")
  # layout = "sections": the same list but for the order of the members.
  back <- tryCatch(fromTOML(toTOML(x, layout = "sections"), simplifyVector = FALSE), error = function(e) NULL)
  check(!is.null(back) && same_values(x, back), "a random list written with layout = \"sections\" does not come back with the same values")
}

## ---- optional: under gctorture ---------------------------------------------------
if (nzchar(Sys.getenv("GLAZELITE_TEST_GCTORTURE"))) {
  toml <- paste0('title = "', strrep("T", 80), '"\nday = 2026-12-14\nv = [1.5, inf]\n',
                 paste0("[[r]]\nname = \"", strrep("U", 70), 1:6, "\"\nat = 2026-12-14T10:00:00Z\n", collapse = ""))
  for (simplify in c(TRUE, FALSE)) {
    invisible(gctorture2(step = 1L))
    got <- try(fromTOML(toml, simplifyVector = simplify), silent = TRUE)
    invisible(gctorture2(step = 0L))
    junk <- lapply(1:3000, function(i) paste0(strrep(sample(letters, 1), sample(1:120, 1)), i))
    check(identical(got, fromTOML(toml, simplifyVector = simplify)), paste("gctorture: fromTOML(), simplifyVector =", simplify))
  }
  x <- list(title = strrep("T", 80), t = as.POSIXct(1797242400.5, tz = "UTC"), lt = as.POSIXlt("2026-12-14 10:00:00", tz = "UTC"),
            sub = list(k = strrep("K", 70)), d = data.frame(name = paste0(strrep("U", 70), 1:6), at = as.POSIXct(1797242400 + 1:6, tz = "UTC")))
  invisible(gctorture2(step = 1L))
  got <- try(unclass(toTOML(x)), silent = TRUE)
  invisible(gctorture2(step = 0L))
  junk <- lapply(1:3000, function(i) paste0(strrep(sample(letters, 1), sample(1:120, 1)), i))
  check(identical(got, unclass(toTOML(x))), "gctorture: toTOML()")
}

# ---- found by a review before 0.3.0 -----------------------------------------------

# The character that marks dates inside the reader must be one that no string
# of the document can begin with; U+0008 can also be spelled "\b".
local({
  seven <- 'z = "\\u0001\\u0002\\u0003\\u0004\\u0005\\u0006\\u0007"\n'
  strings <- 'b = "\\bd0\\bfoo"\nc = ["\\bd0\\bx", "\\bd1\\by"]\n'
  got <- tryCatch(fromTOML(paste0(seven, strings)), error = function(e) NULL)
  check(identical(got$b, "\bd0\bfoo") && identical(got$c, c("\bd0\bx", "\bd1\by")), "strings that begin with a backspace")
  # With a date as well, no character is left to mark it: an error, and not
  # a string that is taken for a date.
  check(grepl("dates cannot be read from this document", message_of(fromTOML(paste0(seven, strings, "d = 2026-01-02\n")))),
        "a date in a document that spells U+0001 to U+0008")
  got <- tryCatch(fromTOML(paste0(seven, "d = 2026-01-02\n")), error = function(e) NULL)
  check(identical(got$d, as.Date("2026-01-02")), "a date in a document that spells U+0001 to U+0007")
})

# Arrays of dates nested more than two deep.
local({
  got <- tryCatch(fromTOML("a = [[[2026-01-01, 2026-01-02]], [[2026-01-03, 2026-01-04]]]")$a, error = function(e) NULL)
  want <- list(list(as.Date(c("2026-01-01", "2026-01-02"))), list(as.Date(c("2026-01-03", "2026-01-04"))))
  check(identical(got, want), "an array of arrays of arrays of dates")
  got <- tryCatch(fromTOML("a = [[2026-01-01, 2026-01-02], [2026-01-03, 2026-01-04]]")$a, error = function(e) NULL)
  check(identical(got, list(as.Date(c("2026-01-01", "2026-01-02")), as.Date(c("2026-01-03", "2026-01-04")))), "an array of arrays of dates")
  got <- tryCatch(fromTOML("a = [[[2026-01-01T00:00:00Z], [2026-01-02T00:00:00Z]]]")$a, error = function(e) NULL)
  want <- list(list(as.POSIXct("2026-01-01", tz = "UTC"), as.POSIXct("2026-01-02", tz = "UTC")))
  check(identical(got, want), "an array of arrays of arrays of dates with a time")
})

# A fraction of a second of any length.
check(identical(as.numeric(fromTOML(paste0("d = 2024-01-02T03:04:05.25", strrep("0", 200), "Z"))$d), 1704164645.25), "a long fraction of a second")
check(identical(as.numeric(fromTOML("d = 2024-01-02T03:04:05.5Z")$d), 1704164645.5), "a short fraction of a second")

# A data frame is not a table, whatever its size.
for (x in list(data.frame(a = 1), data.frame(), data.frame(a = integer())))
  check(grepl("must be a named list", message_of(toTOML(x))), "toTOML() of a data frame at the top level")
check(identical(unclass(toTOML(list())), ""), "toTOML() of an empty list")

# A date too large to count is outside the years of TOML, not missing.
check(grepl("outside the years 0 to 9999", message_of(toTOML(list(d = structure(1e10, class = "Date"))))), "toTOML() of a date beyond counting")

# ---- found by a second review before 0.3.0 ----------------------------------------

# A missing cell of a list column, and a factor level that is NA.
local({
  roundtrip <- function(column) {
    df <- data.frame(id = seq_along(column))
    df$v <- column
    fromTOML(toTOML(list(rows = df)))$rows$v
  }
  check(identical(roundtrip(list(NA_integer_, 2:3)), list(NULL, 2:3)), "toTOML(): NA_integer_ in a list column")
  # A column of single values that is missing in some rows comes back as a
  # vector with NA, as in fromJSON().
  check(identical(roundtrip(list(NA, NA_real_, NA_character_, 1L)), c(NA, NA, NA, 1L)), "toTOML(): single NA in a list column")
  check(identical(roundtrip(list(NaN, 1)), c(NaN, 1)), "toTOML(): NaN in a list column is a value")
  check(identical(roundtrip(list(factor(NA), "a")), c(NA, "a")), "toTOML(): a missing factor in a list column")
  check(identical(roundtrip(list(addNA(factor(NA)), "a")), c(NA, "a")), "toTOML(): a factor level NA in a list column")
  check(grepl("holds one", message_of(toTOML(list(rows = local({ d <- data.frame(id = 1:2); d$v <- list(c(1L, NA), 2L); d }))))),
        "toTOML(): NA inside a longer vector in a list column")
  check(identical(roundtrip(addNA(factor(c("A", NA)))), c("A", NA)), "toTOML(): a factor level that is NA")
  check(grepl("holds one", message_of(toTOML(list(f = addNA(factor(c("A", NA))))))), "toTOML(): a factor level that is NA outside a data frame")
})

# A date marker is found although the document spells all eight escapes as
# text: behind an escaped backslash, in a literal string, in a comment.
local({
  text <- paste0("\\u000", 1:8, collapse = "")
  x <- list(day = as.Date("2026-12-16"), text = text)
  check(identical(fromTOML(toTOML(x)), x), "dates beside escaped backslashes")
  doc <- paste0("day = 2026-12-16\nlit = '", text, "\\b'\nml = '''", text, "'''\n# ", text, "\n")
  got <- tryCatch(fromTOML(doc), error = function(e) NULL)
  check(identical(got$day, as.Date("2026-12-16")) && identical(got$lit, paste0(text, "\\b")), "dates beside literal strings and comments")
  doc <- paste0('day = 2026-12-16\na = ["""x"""", "', paste0("\\u000", 1:7, collapse = ""), '"]\n')
  got <- tryCatch(fromTOML(doc), error = function(e) NULL)
  check(identical(got$day, as.Date("2026-12-16")) && identical(got$a, c('x"', intToUtf8(1:7))),
        "dates beside a multi-line string that ends with a quote")
  check(identical(fromTOML('d = 2026-12-16\ns = "\\u0001\\U00000002\\x03\\u0004\\u0005\\u0006\\u0007"')$d, as.Date("2026-12-16")),
        "dates beside seven real escapes")
  check(grepl("dates cannot be read", message_of(fromTOML('d = 2026-12-16\ns = "\\u0001\\U00000002\\x03\\u0004\\u0005\\u0006\\u0007\\b"'))),
        "dates beside all eight real escapes")
})

# The second 60 is a leap second; with an offset only at 23:59:60 in UTC on
# the last day of a month.
local({
  utc <- function(s) as.POSIXct(s, tz = "UTC")
  check(nzchar(message_of(fromTOML("v = 2024-02-29T12:12:60Z"))), "leap second in the middle of a day")
  check(nzchar(message_of(fromTOML("v = 2024-02-28T23:59:60Z"))), "leap second on a day that is not the last of its month")
  check(nzchar(message_of(fromTOML("v = 2016-12-31T23:59:60+01:00"))), "leap second at 22:59:60 in UTC")
  check(identical(fromTOML("v = 2016-12-31T23:59:60Z")$v, utc("2017-01-01")), "leap second at the end of a year")
  check(identical(fromTOML("v = 2017-01-01T00:59:60+01:00")$v, utc("2017-01-01")), "leap second with an offset")
  check(identical(fromTOML("v = 2016-12-31T18:59:60-05:00")$v, utc("2017-01-01")), "leap second with a negative offset")
  check(identical(as.numeric(fromTOML("v = 2015-06-30T23:59:60.5Z")$v), as.numeric(utc("2015-07-01")) + 0.5), "leap second with a fraction")
  check(identical(fromTOML("v = 2024-02-29T23:59:60Z")$v, utc("2024-03-01")), "leap second at the end of February")
  check(identical(fromTOML("v = 2024-02-29T12:12:60")$v, utc("2024-02-29 12:13:00")), "second 60 without an offset")
  check(identical(fromTOML("v = 12:12:60")$v, "12:12:60"), "second 60 in a time of day")
  check(nzchar(message_of(fromTOML("v = 2024-02-29T12:12:61Z"))), "second 61")
})

if (length(problems)) {
  counts <- table(problems)
  stop(length(counts), " kind(s) of problem:\n  ", paste(sprintf("%s (%d)", names(counts), as.integer(counts)), collapse = "\n  "), call. = FALSE)
}
