library(glazelite)
# Nothing to test where the package was built without its reader and writer;
# tests/availability.R covers that build.
if (!glazelite_available()) quit(save = "no", status = 0)

# The writer against jsonlite::toJSON(): (a) exact strings, which hold
# without jsonlite, and (b) a comparison with jsonlite over many objects and
# options where jsonlite is installed.

failures <- character()
check <- function(ok, what) if (!isTRUE(ok)) failures <<- c(failures, what)
json <- function(...) as.character(toJSON(...))
try1 <- function(expr) tryCatch(suppressMessages(expr), error = function(e) paste("ERROR:", conditionMessage(e)))
is <- function(actual, expected) {
  what <- deparse(substitute(actual), width.cutoff = 500L)[1L]
  ok <- identical(actual, expected)
  if (!ok) what <- paste0(what, "\n    got:  ", paste(actual, collapse = " "), "\n    want: ", expected)
  check(ok, what)
}
fails_with <- function(expr, pattern) {
  msg <- tryCatch({ force(expr); "" }, error = function(e) conditionMessage(e))
  check(grepl(pattern, msg, fixed = TRUE), paste("error", sQuote(pattern), "expected, got", sQuote(msg)))
}

# S4 classes for the tests, defined where the test runs.
setClass("GlazeltePt", representation(x = "numeric", y = "character"), where = globalenv())
setClass("GlazelteNum", contains = "numeric", where = globalenv())

# ---- (a) exact strings ------------------------------------------------------------

## Signature as jsonlite's; options from ... by name; unknown names ignored.
is(names(formals(toJSON)), c("x", "dataframe", "matrix", "Date", "POSIXt", "factor",
                             "complex", "raw", "null", "na", "auto_unbox", "digits",
                             "pretty", "force", "..."))
is(names(formals(stream_out)), c("x", "con", "pagesize", "verbose", "prefix", "..."))
is(json(1, no_such_option = TRUE), "[1]")
fails_with(toJSON(1, indent = 2), "matched by multiple actual arguments")

## unbox() of a data frame: its row, except in the "columns" layout, which
## jsonlite writes like any data frame. A column that needs converting
## (complex, raw) once made the "columns" case fail inside the writer.
unboxed <- data.frame(a = 1, b = "x")
unboxed$z <- 1i
is(json(unbox(unboxed)), '{"a":1,"b":"x","z":"0+1i"}')
is(json(unbox(unboxed), dataframe = "values"), '[1,"x","0+1i"]')
is(json(unbox(unboxed[1:2]), dataframe = "columns"), '{"a":[1],"b":["x"]}')
is(json(unbox(unboxed), dataframe = "columns"), '{"a":[1],"b":["x"],"z":["0+1i"]}')
unboxed$z <- as.raw(7)
is(try1(json(unbox(unboxed), dataframe = "columns")), '{"a":[1],"b":["x"],"z":["Bw=="]}')
is(try1(json(unbox(data.frame(a = structure(1, class = "foo"))), dataframe = "columns", force = TRUE)),
   '{"a":[1]}')

## The two kept defaults, and na given (D3, D4).
is(json(c(1.5, NA, NaN, Inf)), "[1.5,null,null,null]")
is(json(c(1.5, NA, NaN, Inf), na = "string"), '[1.5,"NA","NaN","Inf"]')
is(json(c(1.5, NA), na = "null"), "[1.5,null]")
is(json(pi), "[3.141592653589793]")
# 1e300 as a hex literal: R reads the decimal literal inexactly where long
# double is double (arm64 macOS).
is(json(c(0x1.7e43c8800759cp+996, 1/3)), "[1E300,0.3333333333333333]")  # jsonlite: 1e+300, 0.333333333333333

# Rounding to digits: an exact tie goes to the even digit, as in round() and
# signif(), and a subnormal number keeps its value, on every platform. On
# Windows no printf does both, so the package does not use printf there.
ties <- c(0.5, 1.5, 2.5, -2.5, 0.25, 0.125, 0.375, 9636.5, 2147483648.5, 2147483649.5)
is(json(ties, digits = I(1)), "[0.5,2,2,-2,0.2,0.1,0.4,1e+04,2e+09,2e+09]")
is(json(ties, digits = I(2)), "[0.5,1.5,2.5,-2.5,0.25,0.12,0.38,9.6e+03,2.1e+09,2.1e+09]")
is(json(ties, digits = 0), "[0,2,2,-2,0,0,0,9636,2147483648,2147483650]")
tiny <- c(.Machine$double.xmin * .Machine$double.eps, .Machine$double.xmin / 2, .Machine$double.xmin)
is(json(tiny, digits = I(3)), "[4.94e-324,1.11e-308,2.23e-308]")
is(json(tiny, digits = 0), "[5e-324,1e-308,2e-308]")
is(json(tiny, digits = 15), "[4.940656458412465e-324,1.112536929253601e-308,2.225073858507201e-308]")
df_na <- data.frame(a = c(1, NA), b = c("x", NA))
is(json(df_na), '[{"a":1,"b":"x"},{}]')
is(json(df_na, na = "null"), '[{"a":1,"b":"x"},{"a":null,"b":null}]')
is(json(df_na, na = "string"), '[{"a":1,"b":"x"},{"a":"NA","b":"NA"}]')
is(json(list(df_na), na = "null"), '[[{"a":1,"b":"x"},{"a":null,"b":null}]]')

## digits = I(n) gives up to 17 significant digits, as in jsonlite.
is(json(pi, digits = I(20)), "[3.1415926535897931]")
is(json(pi, digits = I(17)), "[3.1415926535897931]")
is(json(pi, digits = I(16)), "[3.141592653589793]")
is(json(0.1, digits = I(17)), "[0.10000000000000001]")
is(json(pi, digits = 3, use_signif = TRUE), "[3.14]")
is(json(pi * 1000, digits = I(3), use_signif = FALSE), "[3141.593]")
is(unclass(toTOML(list(x = pi), digits = I(20))), "x = 3.14159265358979\n")

## Keys made unique as jsonlite does.
is(json(list(a = 1, 2, `2` = 3, a = 4)), '{"a":[1],"2":[2],"2.1":[3],"a.1":[4]}')
is(json(list(a = 1, a = 2, a = 3)), '{"a":[1],"a.1":[2],"a.2":[3]}')
is(json(data.frame(a = 1, a = 2, check.names = FALSE)), '[{"a":1,"a.1":2}]')
is(json(setNames(data.frame(1, 2), c("", "b"))), '[{"1":1,"b":2}]')
is(json(list(a.b = 1, a_b = 2), no_dots = TRUE), '{"a_b":[1],"a_b.1":[2]}')
big <- setNames(as.list(1:20), c(letters[1:19], "a"))
check(grepl('"a.1":[20]', json(big), fixed = TRUE), "keys: a repeated name among more than 16")
# Empty names made in different ways are all positions.
empties <- c("", enc2utf8(""), iconv("", to = "UTF-8"), rawToChar(raw(0)), substr("abc", 1, 0),
             sprintf("%s", ""))
for (e in empties) is(json(setNames(list(1, 2), c(e, "1"))), '{"1":[1],"1.1":[2]}')
bytes <- ""; Encoding(bytes) <- "bytes"
is(json(setNames(list(1, 2), c(bytes, "1"))), '{"1":[1],"1.1":[2]}')

## Row names that are all digits are not written by default.
is(json(data.frame(a = 1:2, row.names = c("1", "2"))), '[{"a":1},{"a":2}]')
is(json(data.frame(a = 1:2, row.names = c("1", "x"))), '[{"a":1,"_row":"1"},{"a":2,"_row":"x"}]')
is(json(data.frame(a = 1:2, row.names = c("1", "2")), rownames = TRUE),
   '[{"a":1,"_row":"1"},{"a":2,"_row":"2"}]')

## matrix = "columnmajor"
is(json(matrix(1:6, 2), matrix = "columnmajor"), "[[1,2],[3,4],[5,6]]")
is(json(array(1:8, c(2, 2, 2)), matrix = "columnmajor"), "[[[1,2],[3,4]],[[5,6],[7,8]]]")
is(json(array(integer(), c(2, 0, 3)), matrix = "columnmajor"), "[[],[],[]]")
is(json(array(integer(), c(2, 3, 0)), matrix = "columnmajor"), "[]")
dfm <- data.frame(id = 1:2); dfm$m <- matrix(1:4, 2)
is(json(dfm, matrix = "columnmajor"), '[{"id":1,"m":[1,3]},{"id":2,"m":[2,4]}]')
is(json(dfm, matrix = "columnmajor", dataframe = "columns"), '{"id":[1,2],"m":[[1,2],[3,4]]}')

## Complex numbers
is(json(c(1+2i, 3.5-1i), digits = 2), '["1+2i","3.5-1i"]')
is(json(1.25+0i), '["1.25+0i"]')
is(json(c(1+2i, NA), complex = "list"), '{"real":[1,null],"imaginary":[2,0]}')
is(json(c(1+2i, NA), complex = "list", na = "string"), '{"real":[1,"NA"],"imaginary":[2,0]}')
is(json(c(1+2i, NA, complex(real = Inf, imaginary = 1)), digits = 3), '["1+2i",null,"Inf+1i"]')
is(json(c(1+2i, NA, complex(real = Inf, imaginary = 1)), digits = 3, na = "null"), '["1+2i",null,null]')
is(json(c(1+2i, NA), digits = 3, na = "string"), '["1+2i","NA"]')
is(json(data.frame(z = c(1+2i, NA)), digits = 3), '[{"z":"1+2i"},{}]')
is(json(data.frame(z = c(1+2i, 3i)), complex = "list"),
   '[{"z":{"real":1,"imaginary":2}},{"z":{"real":0,"imaginary":3}}]')
is(json(unbox(1+2i), digits = 3), '"1+2i"')
is(json(matrix(c(1+2i, 3i, 2, 4), 2), digits = 3), '[["1+2i","2+0i"],["0+3i","4+0i"]]')

## Raw vectors
r <- as.raw(c(1, 2, 255))
is(json(r), '["AQL/"]')
is(json(r, auto_unbox = TRUE), '"AQL/"')
is(json(raw(0)), '[""]')
is(json(I(as.raw(1)), auto_unbox = TRUE), '["AQ=="]')
is(json(unbox(as.raw(1))), '"AQ=="')
is(json(r, raw = "hex"), '["1","2","ff"]')
is(json(r, raw = "int"), "[1,2,255]")
is(json(r, raw = "mongo"), '{"$binary":"AQL/","$type":"5"}')
is(json(structure(r, type = "0"), raw = "mongo"), '{"$binary":"AQL/","$type":"0"}')
is(json(r, raw = "js"), "(new Uint8Array([1,2,255]))")
is(json(list(a = r), raw = "js", pretty = TRUE), '{\n  "a": (new Uint8Array([1,2,255]))\n}')
is(json(data.frame(r = as.raw(c(1, 255)))), '[{"r":"1"},{"r":"ff"}]')
is(json(data.frame(r = as.raw(c(1, 255))), dataframe = "columns"), '{"r":["Af8="]}')
# Base64 lines of 72 characters, joined by \n as in jsonlite.
b64 <- json(as.raw(rep(1, 55)))
is(b64, paste0('["', strrep("AQEB", 18), '\\nAQ=="]'))
is(json(as.raw(rep(1, 54))), paste0('["', strrep("AQEB", 18), '\\n"]'))
fails_with(toJSON(matrix(as.raw(1:4), 2)), "raw matrix")
is(json(matrix(as.raw(1:4), 2), raw = "hex"), '[["1","3"],["2","4"]]')

## Functions, environments, S4, other classes, force
is(json(function(x) x + 1), '["function (x) ","x + 1"]')
fails_with(toJSON(function(x) x, fun = "list"), "No method asJSON S3 class: name")
fails_with(toJSON(new.env()), "No method asJSON S3 class: environment")
is(json(new.env(), force = TRUE), "{}")
is(json(list(e = new.env()), force = TRUE, null = "null"), '{"e":{}}')
is(json(quote(f(x)), force = TRUE), "{}")
fails_with(toJSON(new("GlazeltePt", x = 1, y = "a")), "No method for S4 class:GlazeltePt")
is(json(new("GlazeltePt", x = 1, y = "a"), force = TRUE), '{"x":[1],"y":["a"],"class":["GlazeltePt"]}')
is(json(new("GlazelteNum", c(1.5, 2.5))), "[1.5,2.5]")
fails_with(toJSON(structure(1:3, class = "foo")), "No method asJSON S3 class: foo")
is(json(structure(c(1.5, 2), class = "foo"), force = TRUE), "[1.5,2]")
# jsonlite writes {} for these integers (its issue 479); glazelite writes
# them like doubles. From R 4.6, summary() of a character vector is such an
# integer vector.
is(json(structure(1L, class = "foo"), force = TRUE), "[1]")
is(json(structure(c(a = 1L, NA, 3L), class = c("summaryDefault", "table")), force = TRUE), "[1,null,3]")
is(json(structure(c(a = 1L, NA), class = "foo"), force = TRUE, na = "string", keep_vec_names = TRUE), '{"a":1,"2":"NA"}')
is(json(list(n = structure(3L, class = "foo")), force = TRUE, auto_unbox = TRUE), '{"n":3}')
is(json(structure(1:2, class = "foo"), force = TRUE), json(structure(1:2, class = "foo", dim = 2L), force = TRUE))
is(try1(json(structure(1L, class = "foo"))), "ERROR: No method asJSON S3 class: foo")
is(json(pairlist(a = 1, b = "x")), '{"a":[1],"b":["x"]}')

## hms, ITime, blob, vctrs (built with structure(), without the packages)
h <- structure(c(3600, NA, 59.5), class = c("hms", "difftime"), units = "secs")
is(json(h, hms = "secs"), "[3600,null,59.5]")
is(json(unbox(structure(60, class = c("hms", "difftime"), units = "secs")), hms = "secs"), "60")
it <- structure(c(3600L, 60L), class = "ITime")  # as.character() as data.table has it, if loaded
is(json(it), paste0("[\"", paste(as.character(it), collapse = "\",\""), "\"]"))
blob <- structure(list(as.raw(1:3), NULL, raw(0)), ptype = raw(0),
                  class = c("blob", "vctrs_list_of", "vctrs_vctr", "list"))
is(json(blob), '["AQID",null,""]')
dfb <- data.frame(id = 1:3); dfb$b <- blob
is(json(dfb), '[{"id":1,"b":"AQID"},{"id":2},{"id":3,"b":""}]')
is(json(structure(1:3, class = c("foo", "vctrs_vctr"))), "[1,2,3]")
is(json(structure(c(1.5, 2), class = c("percent", "vctrs_rcrd", "vctrs_vctr"))), "[1.5,2]")

## keep_vec_names (with jsonlite's message), json_verbatim, time_format
msg <- tryCatch(toJSON(c(a = 1)), message = function(m) "message")
check(!identical(msg, "message"), "no message without keep_vec_names")
msg <- tryCatch(toJSON(c(a = 1), keep_vec_names = TRUE), message = function(m) conditionMessage(m))
check(grepl("keep_vec_names", msg, fixed = TRUE), "keep_vec_names: the message of jsonlite")
kv <- function(...) suppressMessages(json(..., keep_vec_names = TRUE))
is(kv(c(a = 1, b = 2, a = 3)), '{"a":1,"b":2,"a.1":3}')
is(kv(c(a = TRUE, NA)), '{"a":true,"2":null}')
is(kv(c(a = TRUE, NA), pretty = TRUE), '{"a":true,"2":null}')
is(kv(c(a = NA_real_), na = "string"), '{"a":"NA"}')
is(kv(factor(c(a = "x"))), '{"a":"x"}')
is(kv(factor(c(a = "x")), factor = "integer"), "[1]")
is(kv(data.frame(x = c(a = 1))), '[{"x":1,"_row":"a"}]')
v <- structure("[1,2]", class = "json")
is(json(list(a = v), json_verbatim = TRUE), '{"a":[1,2]}')
is(json(list(a = v)), '{"a":["[1,2]"]}')
is(json(data.frame(a = I(structure(c("[1]", NA), class = "json"))), json_verbatim = TRUE, na = "null"),
   '[{"a":[1]},{}]')
fails_with(toJSON(structure(c("1", "2"), class = "json"), json_verbatim = TRUE), "length one")
t1 <- as.POSIXct("2026-01-02 03:04:05", tz = "UTC")
is(json(t1, time_format = "%Y", POSIXt = "ISO8601"), '["2026"]')
is(json(t1, time_format = "%H:%M", UTC = TRUE), '["03:04"]')
is(json(t1, time_format = "%Y", POSIXt = "epoch"), "[1767323045000]")
is(json(unbox(as.POSIXlt(t1)), UTC = TRUE), '"2026-01-02 03:04:05"')

## Equal names in different encodings are the same key (jsonlite's
## make.unique() may or may not see that, depending on where R keeps them).
lat <- "caf\xe9"
Encoding(lat) <- "latin1"
utf <- enc2utf8(lat)
is(json(setNames(list(1, 2), c(lat, utf))), '{"caf\u00e9":[1],"caf\u00e9.1":[2]}')
is(json(setNames(list(1, 2, 3), c(lat, "x", utf))), '{"caf\u00e9":[1],"x":[2],"caf\u00e9.1":[3]}')
is(json(setNames(list(1, 2), c(lat, "x"))), '{"caf\u00e9":[1],"x":[2]}')
is(json(structure(list(1, 2), names = c(lat, utf), row.names = 1L, class = "data.frame")),
   '[{"caf\u00e9":1,"caf\u00e9.1":2}]')
is(json(structure(list(1, 2), names = c(lat, utf), row.names = 1L, class = "data.frame"), dataframe = "columns"),
   '{"caf\u00e9":[1],"caf\u00e9.1":[2]}')
is(kv(setNames(1:2, c(lat, utf))), '{"caf\u00e9":1,"caf\u00e9.1":2}')
# Also after records whose keys are ASCII, and in records of a list.
is(json(list(list(a = 1, b = 2), list(a = 3, b = 4), setNames(list(1, 2), c(lat, utf)), list(a = 5, b = 6))),
   '[{"a":[1],"b":[2]},{"a":[3],"b":[4]},{"caf\u00e9":[1],"caf\u00e9.1":[2]},{"a":[5],"b":[6]}]')
is(json(list(setNames(list(1, 2), c("x", lat)), setNames(list(1, 2), c("x", utf)), setNames(list(1, 2), c(lat, utf)))),
   '[{"x":[1],"caf\u00e9":[2]},{"x":[1],"caf\u00e9":[2]},{"caf\u00e9":[1],"caf\u00e9.1":[2]}]')
manykeys <- setNames(as.list(1:40), rep(c("k", lat, utf, "m"), 10))
is(names(fromJSON(json(manykeys), simplifyVector = FALSE)), make.unique(enc2utf8(names(manykeys))))

## Date-times wrapped in I(), in every mode (format() once called format.AsIs()).
t0 <- as.POSIXct("2026-01-01 10:00:00", tz = "UTC")
is(json(I(t0)), '["2026-01-01 10:00:00"]')
is(json(I(t0), POSIXt = "ISO8601", UTC = TRUE), '["2026-01-01T10:00:00Z"]')
is(json(I(t0), POSIXt = "epoch"), "[1767261600000]")
is(json(I(t0), POSIXt = "mongo"), '[{"$date":1767261600000}]')
is(json(I(t0), time_format = "%H"), '["10"]')
is(json(list(t = I(t0)), auto_unbox = TRUE), '{"t":["2026-01-01 10:00:00"]}')
is(json(data.frame(t = I(t0 + c(0, 86400)))), '[{"t":"2026-01-01 10:00:00"},{"t":"2026-01-02 10:00:00"}]')

## Warnings and messages of R code that the writer calls reach the caller's
## handlers; errors keep their message.
format.glazelite_test_warns <- function(x, ...) {
  warning("careful")
  message("note")
  rep("w", length(x))
}
tw <- structure(t0, class = c("glazelite_test_warns", "POSIXct", "POSIXt"))
seen <- character()
out <- withCallingHandlers(json(list(a = tw, b = tw)),
                           warning = function(w) { seen <<- c(seen, conditionMessage(w)); invokeRestart("muffleWarning") },
                           message = function(m) { seen <<- c(seen, conditionMessage(m)); invokeRestart("muffleMessage") })
is(out, '{"a":["w"],"b":["w"]}')
is(seen, c("careful", "note\n", "careful", "note\n"))
is(tryCatch(json(tw), warning = function(w) conditionMessage(w)), "careful")
is(suppressWarnings(suppressMessages(json(tw))), '["w"]')
op <- options(warn = 2)
fails_with(suppressMessages(toJSON(tw)), "careful")
options(op)
p <- tempfile(fileext = ".json")
is(tryCatch(write_json(tw, p), warning = function(w) conditionMessage(w)), "careful")
is(tryCatch(stream_out(list(list(t = tw)), p), warning = function(w) conditionMessage(w)), "careful")
is(tryCatch(stream_out(list(list(t = tw)), textConnection("tc_out", "w", local = TRUE)),
            warning = function(w) conditionMessage(w)), "careful")
unlink(p)
# toTOML() knows no other classes; "noquote" changes nothing there.
as.POSIXct.noquote <- function(x, ...) {
  warning("toml careful")
  structure(unclass(x), class = c("POSIXct", "POSIXt"), tzone = "UTC")
}
seen <- character()
toml_text <- withCallingHandlers(toTOML(list(t = structure(t0, class = c("noquote", "POSIXct", "POSIXt")))),
                                 warning = function(w) { seen <<- c(seen, conditionMessage(w)); invokeRestart("muffleWarning") })
rm(as.POSIXct.noquote)
is(seen, "toml careful")
is(unclass(toml_text), "t = 2026-01-01T10:00:00Z\n")
format.glazelite_test_fails <- function(x, ...) stop("boom in format")
fails_with(toJSON(structure(t0, class = c("glazelite_test_fails", "POSIXct", "POSIXt"))), "boom in format")
is(tryCatch(toJSON(new.env()), error = function(e) deparse(conditionCall(e))[1]), "toJSON(new.env())")
# A warning before an error is still given.
format.glazelite_test_both <- function(x, ...) { warning("first"); stop("then") }
seen <- character()
msg <- tryCatch(withCallingHandlers(toJSON(structure(t0, class = c("glazelite_test_both", "POSIXct", "POSIXt"))),
                                    warning = function(w) { seen <<- c(seen, conditionMessage(w)); invokeRestart("muffleWarning") }),
                error = function(e) conditionMessage(e))
is(c(seen, msg), c("first", "then"))

## unbox() of a complex number with complex = "list": unbox() is dropped and
## I() kept, as in jsonlite.
is(json(list(a = unbox(1+2i)), complex = "list"), '{"a":{"real":[1],"imaginary":[2]}}')
is(json(list(a = unbox(1+2i)), complex = "list", auto_unbox = TRUE), '{"a":{"real":1,"imaginary":2}}')
is(json(list(a = I(1+2i)), complex = "list", auto_unbox = TRUE), '{"a":{"real":[1],"imaginary":[2]}}')
is(json(unbox(as.raw(1)), raw = "hex"), '"1"')

## always_decimal does not apply to dates and date-times written as numbers.
is(json(as.Date("2026-01-01"), Date = "epoch", always_decimal = TRUE), "[20454]")
is(json(as.Date("2026-01-01") + 0.5, Date = "epoch", always_decimal = TRUE), "[20454.5]")
is(json(t0, POSIXt = "epoch", always_decimal = TRUE), "[1767261600000]")
is(json(t0, POSIXt = "epoch", always_decimal = TRUE, digits = 2), "[1767261600000]")
is(json(t0, POSIXt = "mongo", always_decimal = TRUE), '[{"$date":1767261600000}]')
is(json(data.frame(d = as.Date("2026-01-01"), t = t0, x = 1), Date = "epoch", POSIXt = "epoch",
        always_decimal = TRUE), '[{"d":20454,"t":1767261600000,"x":1.0}]')
is(json(c(as.Date("2026-01-01"), NA), Date = "epoch", always_decimal = TRUE, na = "string"), '[20454,"NA"]')

## keep_vec_names: a time series and JSON text stay arrays, as in jsonlite.
is(kv(ts(c(a = 1, b = 2))), "[1,2]")
is(kv(structure(c(a = 1, b = 2), class = "mts")), "[1,2]")
is(kv(structure(c(a = "[1]", b = "2"), class = "json")), '["[1]","2"]')
is(kv(list(x = ts(c(a = 1, b = 2))), auto_unbox = TRUE), '{"x":[1,2]}')

## Dates, factors and date-times written as text are flat also with
## dimensions; written as numbers they are arrays, as in jsonlite.
dm <- structure(as.Date("2026-01-01") + 0:3, dim = c(2L, 2L))
fm <- structure(c(1L, 2L, 3L, 1L), levels = c("a", "b", "c"), class = "factor", dim = c(2L, 2L))
tm <- structure(t0 + 86400 * 0:3, dim = c(2L, 2L))
is(json(dm), '["2026-01-01","2026-01-02","2026-01-03","2026-01-04"]')
is(json(dm, matrix = "columnmajor"), '["2026-01-01","2026-01-02","2026-01-03","2026-01-04"]')
is(json(dm, Date = "epoch"), "[[20454,20456],[20455,20457]]")
is(json(dm, Date = "epoch", matrix = "columnmajor"), "[[20454,20455],[20456,20457]]")
is(json(fm), '["a","b","c","a"]')
is(json(fm, factor = "integer"), "[[1,3],[2,1]]")
is(json(tm, POSIXt = "ISO8601"), '["2026-01-01T10:00:00","2026-01-02T10:00:00","2026-01-03T10:00:00","2026-01-04T10:00:00"]')
is(json(tm, POSIXt = "epoch"), "[[1767261600000,1767434400000],[1767348000000,1767520800000]]")
is(json(structure(as.Date("2026-01-01"), dim = c(1L, 1L)), auto_unbox = TRUE), '"2026-01-01"')
dfd <- data.frame(id = 1:2)
dfd$d <- dm
dfd$f <- fm
is(json(dfd, dataframe = "columns"),
   '{"id":[1,2],"d":["2026-01-01","2026-01-02","2026-01-03","2026-01-04"],"f":["a","b","c","a"]}')
is(json(dfd, dataframe = "columns", Date = "epoch", factor = "integer"),
   '{"id":[1,2],"d":[[20454,20456],[20455,20457]],"f":[[1,3],[2,1]]}')
is(unclass(toYAML(list(d = dm))), "d:\n  - [2026-01-01, 2026-01-03]\n  - [2026-01-02, 2026-01-04]\n")  # unchanged

## List matrices and arrays, and data frame columns of more than two
## dimensions, as jsonlite writes them; the elements of a list matrix are
## written without auto_unbox and keep_vec_names.
lm <- do.call(rbind, list(list(a = 1, b = "x"), list(a = 2, b = "y")))
is(json(lm), '[[[1],["x"]],[[2],["y"]]]')
is(json(lm, matrix = "columnmajor"), '[[[1],[2]],[["x"],["y"]]]')
is(json(lm, auto_unbox = TRUE), '[[[1],["x"]],[[2],["y"]]]')
is(json(list(k = 1, m = lm), auto_unbox = TRUE), '{"k":1,"m":[[[1],["x"]],[[2],["y"]]]}')
is(json(lm, pretty = TRUE), '[\n  [[1], ["x"]],\n  [[2], ["y"]]\n]')
ln <- matrix(list(list(z = 1, w = "a"), 1:3, c(q = 1), NULL), 2)
is(json(ln, auto_unbox = TRUE, keep_vec_names = TRUE), '[[{"z":[1],"w":["a"]},[1]],[[1,2,3],{}]]')
is(json(ln, null = "null"), '[[{"z":[1],"w":["a"]},[1]],[[1,2,3],null]]')
is(json(array(as.list(1:8), c(2, 2, 2))), "[[[[1],[5]],[[3],[7]]],[[[2],[6]],[[4],[8]]]]")
is(json(array(list(1, "a"), 2), auto_unbox = TRUE), '[[1],["a"]]')
is(json(matrix(list(), 0, 2)), "[]")
is(json(matrix(list(), 2, 0)), "[[],[]]")
dfl <- data.frame(id = 1:2)
dfl$m <- ln
is(json(dfl), '[{"id":1,"m":[{"z":[1],"w":["a"]},[1]]},{"id":2,"m":[[1,2,3],{}]}]')
is(json(dfl, dataframe = "columns"), '{"id":[1,2],"m":[[{"z":[1],"w":["a"]},[1]],[[1,2,3],{}]]}')
is(json(dfl, dataframe = "values"), '[[1,[{"z":[1],"w":["a"]},[1]]],[2,[[1,2,3],{}]]]')
dfa <- data.frame(id = 1:2)
dfa$a <- array(c(1.5, NA, 3:8), c(2, 2, 2))
is(json(dfa), '[{"id":1,"a":[[1.5,5],[3,7]]},{"id":2,"a":[[null,6],[4,8]]}]')
is(json(dfa, na = "string"), '[{"id":1,"a":[[1.5,5],[3,7]]},{"id":2,"a":[["NA",6],[4,8]]}]')
is(json(dfa, matrix = "columnmajor"), '[{"id":1,"a":[[1.5,3],[5,7]]},{"id":2,"a":[[null,4],[6,8]]}]')
is(json(dfa, dataframe = "columns"), '{"id":[1,2],"a":[[[1.5,5],[3,7]],[[null,6],[4,8]]]}')
is(json(dfa, dataframe = "values"), '[[1,[[1.5,5],[3,7]]],[2,[[null,6],[4,8]]]]')
is(json(dfa, pretty = TRUE), paste0('[\n  {\n    "id": 1,\n    "a": [\n      [1.5, 5],\n      [3, 7]\n    ]\n  },\n',
                                    '  {\n    "id": 2,\n    "a": [\n      [null, 6],\n      [4, 8]\n    ]\n  }\n]'))
dfa$a <- array(1:16, c(2, 2, 2, 2))
is(json(dfa), '[{"id":1,"a":[[[1,9],[5,13]],[[3,11],[7,15]]]},{"id":2,"a":[[[2,10],[6,14]],[[4,12],[8,16]]]}]')
dfa$a <- array(1:2, 2)
is(json(dfa, dataframe = "columns"), '{"id":[1,2],"a":[1,2]}')
is(json(dfa), '[{"id":1,"a":1},{"id":2,"a":2}]')
check(inherits(try(toYAML(list(m = lm)), silent = TRUE), "try-error"), "toYAML(list matrix) still fails")

## stream_out(): prefix, and the console as default
p <- tempfile(fileext = ".ndjson")
stream_out(data.frame(a = 1:2, r = as.raw(c(1, 255))), p, prefix = "\036")
is(readLines(p), c('\036{"a":1,"r":"1"}', '\036{"a":2,"r":"ff"}'))
stream_out(data.frame(a = 1:2), p, prefix = NA)
is(readLines(p), c('{"a":1}', '{"a":2}'))
unlink(p)
is(capture.output(stream_out(data.frame(a = 1:2))), c('{"a":1}', '{"a":2}'))

## toTOML() and toYAML() are unchanged: classes they do not know still fail.
check(inherits(try(toTOML(list(z = 1i)), silent = TRUE), "try-error"), "toTOML(complex) fails")
check(inherits(try(toYAML(list(r = as.raw(1))), silent = TRUE), "try-error"), "toYAML(raw) fails")
check(inherits(try(toYAML(list(h = h)), silent = TRUE), "try-error"), "toYAML(hms) fails")

## stream_out() to a connection writes each page from its own rows: the same
## lines as one page, also for date-times, factors, list columns and row
## names, and for a list of records.
sdf <- data.frame(t = as.POSIXct("2026-01-01 10:00:00", tz = "UTC") + 3600 * (0:4),
                  f = factor(c("a", "b", NA, "a", "b")), x = c(1.5, NA, 3, 4, 5))
sdf$l <- list(1:2, NULL, "z", list(a = 1), 3)
rownames(sdf) <- c("r1", "r2", "r3", "r4", "r5")
for (rn in list(NULL, TRUE, FALSE)) {
  a <- list(pagesize = 2, verbose = FALSE, POSIXt = "ISO8601")
  a$rownames <- rn
  one <- capture.output(do.call(stream_out, c(list(sdf, stdout()), modifyList(a, list(pagesize = 100)))))
  paged <- capture.output(do.call(stream_out, c(list(sdf, stdout()), a)))
  check(identical(paged, one) && length(one) == 5L, paste("stream_out() in pages, rownames =", deparse(rn)))
}
auto <- data.frame(x = 1:5)
is(capture.output(stream_out(auto, pagesize = 2, rownames = TRUE, verbose = FALSE))[5], '{"x":5,"_row":5}')  # as jsonlite
lrecs <- lapply(1:5, function(i) list(i = i, t = as.Date("2026-01-01") + i))
is(capture.output(stream_out(lrecs, pagesize = 2, verbose = FALSE)),
   capture.output(stream_out(lrecs, pagesize = 10, verbose = FALSE)))

## Keys of objects with more than 16 names (checked with a hash table in
## keys_clash()), and records whose keys alternate between two sets of names
## (remembered by mixed_encodings()) next to names in two encodings.
big <- as.list(1:40)
names(big) <- c(paste0("k", 1:39), "k5")
check(identical(names(fromJSON(json(big))), make.unique(names(big))), "a repeated key among 40")
check(endsWith(json(big, auto_unbox = TRUE), ',"k39":39,"k5.1":40}'), "the repeated key among 40 is k5.1")
names(big) <- c(paste0("k", 1:38), "", "39")
check(endsWith(json(big, auto_unbox = TRUE), ',"k38":38,"39":39,"39.1":40}'), "a position key among 40 equal to a name")
names(big) <- paste0("k", 1:40)
is(substring(json(big, auto_unbox = TRUE), 1L, 15L), '{"k1":1,"k2":2,')
check(!grepl(".1\"", json(big), fixed = TRUE), "no clash among 40 different keys")
e1 <- iconv("caf\xe9", "latin1", "latin1")
e2 <- enc2utf8(e1)
recs <- list(list(id = 1, sub = list(x = 1, y = 2)), list(id = 2, sub = list(x = 3, y = 4)),
             list(id = 3, sub = setNames(list(5, 6), c(e1, e2))), list(id = 4, sub = list(x = 7, y = 8)))
is(json(recs, auto_unbox = TRUE),
   paste0('[{"id":1,"sub":{"x":1,"y":2}},{"id":2,"sub":{"x":3,"y":4}},',
          '{"id":3,"sub":{"café":5,"café.1":6}},{"id":4,"sub":{"x":7,"y":8}}]'))

## A column whose key becomes "_row" only with no_dots keeps it, and the row
## names take the next free key, as in jsonlite; a column named "_row" is
## still replaced by the row names.
rowdf <- data.frame(.row = 1:2, row.names = c("a", "b"))
is(json(rowdf, no_dots = TRUE), '[{"_row":1,"_row.1":"a"},{"_row":2,"_row.1":"b"}]')
is(json(rowdf, no_dots = TRUE, dataframe = "columns"), '{"_row":[1,2],"_row.1":["a","b"]}')
is(json(rowdf, no_dots = TRUE, pretty = TRUE),
   '[\n  {\n    "_row": 1,\n    "_row.1": "a"\n  },\n  {\n    "_row": 2,\n    "_row.1": "b"\n  }\n]')
rowdf2 <- data.frame(.row = 1:2, `_row.1` = 3:4, row.names = c("a", "b"), check.names = FALSE)
is(json(rowdf2, no_dots = TRUE), '[{"_row":1,"_row_1":3,"_row.1":"a"},{"_row":2,"_row_1":4,"_row.1":"b"}]')
is(json(rowdf), '[{".row":1,"_row":"a"},{".row":2,"_row":"b"}]')
is(suppressWarnings(json(data.frame(`_row` = 1:2, row.names = c("a", "b"), check.names = FALSE))),
   '[{"_row":"a"},{"_row":"b"}]')

## A `quote` in the user's workspace does not change how calls and symbols
## are written with force = TRUE.
local({
  shapes <- list(y ~ x, base::quote(a + b), as.name("s"))
  before <- vapply(shapes, function(s) json(s, force = TRUE), "")
  assign("quote", function(...) stop("the user's quote"), envir = globalenv())
  on.exit(rm("quote", envir = globalenv()))
  after <- vapply(shapes, function(s) tryCatch(json(s, force = TRUE), error = conditionMessage), "")
  is(after, before)
})

## Choice arguments: the default, an explicit value, partial matching and
## match.arg()'s errors, with toJSON()'s defaults equal to those of the
## options it passes them to (.pick() in R/json.R relies on that).
wopt <- glazelite:::.writer_options
for (a in c("dataframe", "matrix", "Date", "POSIXt", "factor", "complex", "raw", "null")) {
  choices <- eval(formals(toJSON)[[a]])
  check(identical(choices, eval(formals(wopt)[[a]])), paste("toJSON() and .writer_options() differ in the choices of", a))
  if (a == "complex") next  # passed to the converter, not returned
  check(identical(wopt()[[a]], choices[1]), paste("the default of", a))
  for (ch in choices) check(identical(do.call(wopt, setNames(list(ch), a))[[a]], ch), paste(a, "=", ch))
}
for (a in c("fun", "hms")) {
  choices <- eval(formals(wopt)[[a]])
  for (ch in c(list(choices), as.list(choices))) check(!inherits(try(do.call(wopt, setNames(list(ch), a)), silent = TRUE), "try-error"),
                                                   paste(a, "=", paste(ch, collapse = ",")))
}
is(json(1:2, dataframe = c("rows", "columns", "values"), POSIXt = c("string", "ISO8601", "epoch", "mongo")), "[1,2]")
is(json(data.frame(a = 1:2), dataframe = "col"), '{"a":[1,2]}')
fails_with(toJSON(1, dataframe = "nope"), "'arg' should be one of")
fails_with(toJSON(1, dataframe = c("rows", "columns")), "'arg' must be of length 1")
fails_with(toJSON(1, hms = "x"), "'arg' should be one of")
fails_with(toJSON(1, fun = "x"), "'arg' should be one of")

# ---- (b) comparison with jsonlite ---------------------------------------------------

if (requireNamespace("jsonlite", quietly = TRUE)) {
  # With `na` not given, glazelite writes missing and non-finite numbers as
  # null where jsonlite writes the strings (D3). jsonlite gets digits = NA
  # where glazelite has its default.
  d3 <- function(s) gsub('"(NA|NaN|Inf|-Inf)"', "null", s)
  ours <- function(x, a) try1(as.character(do.call(glazelite::toJSON, c(list(x), a))))
  theirs <- function(x, a) {
    if (is.null(a$digits)) a$digits <- NA
    s <- try1(as.character(do.call(jsonlite::toJSON, c(list(x), a))))
    if (is.null(a$na)) d3(s) else s
  }
  t2 <- as.POSIXct(c("2026-01-02 03:04:05", NA), tz = "UTC")
  dfx <- data.frame(id = 1:3, x = c(1.5, NA, -2), s = c("a", NA, "c\"q"),
                    f = factor(c("u", "v", NA)), d = as.Date(c("2026-01-31", NA, "2026-02-01")),
                    b = c(TRUE, NA, FALSE), stringsAsFactors = FALSE)
  dfx$l <- list(1:2, NULL, "z")
  dfx$m <- matrix(1:6, 3)
  dfx$t <- as.POSIXct(c("2026-01-02 03:04:05", NA, "2026-06-30 23:59:59"), tz = "UTC")
  dfr <- data.frame(a = 1:2, row.names = c("p", "q"))
  objs <- list(
    num = c(1.5, NA, NaN, Inf, -Inf, 12345.5, -0.25), int = c(1L, NA, -5L), lgl = c(TRUE, NA),
    chr = c("a", NA, "é\n\"\\"), one = 3.25, named = c(a = 1, b = 2), empty = numeric(),
    fac = factor(c("x", NA, "y")), date = as.Date(c("2026-01-01", NA)), time = t2,
    lt = as.POSIXlt(t2), mat = matrix(c(1.5, NA, 3, 4), 2), arr = array(1:24, 2:4),
    namedmat = matrix(1:4, 2, dimnames = list(c("r1", "r2"), c("c1", "c2"))),
    list = list(a = 1, b = list(c = "x", d = NULL), e = list()), unnamed = list(1, "a", NULL),
    dup = list(a = 1, a = 2, 3), dots = list(a.b = 1, c = list(d.e = 2)),
    df = dfx, dfr = dfr, dfdup = data.frame(a = 1, a = 2, check.names = FALSE),
    nested = list(x = dfx[1:2, c("id", "x")], y = list(dfx[3, c("s", "d")])),
    cplx = c(1+2i, NA, 3.5-1i), cplxinf = complex(real = Inf, imaginary = 1),
    raw = as.raw(c(0, 15, 255)), raw0 = raw(0), longraw = as.raw(0:200),
    dfraw = data.frame(r = as.raw(c(1, 255)), z = c(1+1i, NA)),
    fun = function(x, y = 2) x + y, hms = h, itime = structure(c(3600L, NA), class = "ITime"),
    blob = blob, longblob = structure(list(as.raw(rep(7, 60))), ptype = raw(0), class = class(blob)),
    vctr = structure(c(1.5, NA), class = c("foo", "vctrs_vctr")),
    s4num = new("GlazelteNum", c(1.5, 2.5)), json = structure('{"k":[1]}', class = "json"),
    ts = ts(c(1.5, 2, NA), start = 2000), unboxed = list(a = unbox(1.5), b = unbox("x"), c = unbox(NA)),
    asis = list(a = I(1), b = I("x")), pl = pairlist(a = 1, b = "x"))
  optsets <- list(
    list(), list(auto_unbox = TRUE), list(pretty = TRUE), list(pretty = 4, auto_unbox = TRUE),
    list(dataframe = "columns"), list(dataframe = "values"), list(matrix = "columnmajor"),
    list(matrix = "columnmajor", dataframe = "columns"), list(Date = "epoch", POSIXt = "epoch"),
    list(POSIXt = "ISO8601", UTC = TRUE), list(POSIXt = "mongo"), list(factor = "integer"),
    list(null = "null"), list(digits = 2), list(digits = I(3)), list(digits = I(17)),
    list(digits = 3, use_signif = TRUE), list(always_decimal = TRUE), list(rownames = TRUE),
    list(rownames = FALSE), list(complex = "list"), list(raw = "hex"), list(raw = "int"),
    list(raw = "mongo"), list(raw = "js"), list(force = TRUE), list(keep_vec_names = TRUE),
    list(json_verbatim = TRUE), list(no_dots = TRUE), list(time_format = "%Y/%m"),
    list(hms = "secs"), list(fun = "list"))
  # Remaining differences, each with its reason. A key is "object|options".
  known <- c(
    # jsonlite recurses without end on a blob unless raw = "base64".
    "blob|raw=hex", "blob|raw=int", "blob|raw=mongo", "blob|raw=js",
    "longblob|raw=hex", "longblob|raw=int", "longblob|raw=mongo", "longblob|raw=js")
  key_of <- function(on, a) {
    a <- a[setdiff(names(a), c("pretty"))]
    paste0(on, "|", paste(names(a), vapply(a, function(v) paste(format(v), collapse = ","), ""),
                          sep = "=", collapse = ","))
  }
  diffs <- character()
  for (a0 in optsets) for (na in list(NULL, "null", "string")) {
    a <- a0
    a$na <- na
    for (on in names(objs)) {
      x <- objs[[on]]
      g <- ours(x, a)
      j <- theirs(x, a)
      if (identical(g, j)) next
      # Both fail: the messages need not agree.
      if (startsWith(g, "ERROR:") && startsWith(j, "ERROR:")) next
      k <- key_of(on, a)
      k0 <- sub(",?na=[a-z]+", "", k)
      if (k %in% known || k0 %in% known) next
      # jsonlite fails with digits = NA for complex numbers, where glazelite
      # gives 15 significant digits, and recurses without end on a blob.
      if (startsWith(j, "ERROR:") && grepl("digits. argument|nested too deeply", j)) next
      diffs <- c(diffs, sprintf("%s\n    glazelite: %s\n    jsonlite:  %s", k, substr(g, 1, 300), substr(j, 1, 300)))
    }
  }
  check(length(diffs) == 0L, paste0(length(diffs), " difference(s) from jsonlite:\n  ",
                                    paste(utils::head(diffs, 20L), collapse = "\n  ")))
}

# ---- optional: under gctorture ------------------------------------------------------

if (nzchar(Sys.getenv("GLAZELITE_TEST_GCTORTURE"))) {
  # The writer calls R for conversions (complex, raw modes, hms, S4, force),
  # for keys (duplicates, no_dots) and for the keep_vec_names message.
  x <- list(z = c(1+2i, NA), r = as.raw(1:70), h = h, b = blob, f = function(x) x,
            dup = list(a = 1, a = strrep("A", 80), 3), v = c(k = 1.5, k = 2.5),
            s4 = new("GlazeltePt", x = 1, y = strrep("Y", 70)),
            d = data.frame(r = as.raw(1:5), z = complex(real = 1:5, imaginary = -1),
                           a = 1, a = paste0(strrep("U", 70), 1:5), check.names = FALSE),
            m = array(1:24, 2:4))
  cases <- list(list(force = TRUE, keep_vec_names = TRUE, digits = 3),
                list(force = TRUE, complex = "list", raw = "hex", matrix = "columnmajor", no_dots = TRUE),
                list(force = TRUE, raw = "mongo", dataframe = "columns", na = "string"))
  for (a in cases) {
    expected <- suppressMessages(do.call(toJSON, c(list(x), a)))
    invisible(gctorture2(step = 1L))
    got <- try(suppressMessages(do.call(toJSON, c(list(x), a))), silent = TRUE)
    invisible(gctorture2(step = 0L))
    junk <- lapply(1:3000, function(i) paste0(strrep(sample(letters, 1), sample(1:120, 1)), i))
    check(identical(got, expected), paste("gctorture: toJSON() with", deparse(a)))
  }
  # List matrices and arrays, array columns, keys in mixed encodings, dates
  # with always_decimal and with dimensions, warnings from callbacks.
  y <- list(lm = lm, ln = ln, la = array(as.list(paste0(strrep("Q", 70), 1:8)), c(2, 2, 2)),
            dfl = dfl, dfa = dfa, keys = manykeys, d = dm, f = fm, t = tm, tw = tw,
            dfd = data.frame(d = as.Date("2026-01-01") + 0:4, t = t0 + 0:4))
  for (a in list(list(always_decimal = TRUE, Date = "epoch", POSIXt = "epoch", auto_unbox = TRUE),
                 list(matrix = "columnmajor", dataframe = "columns", keep_vec_names = TRUE),
                 list(pretty = TRUE, na = "string", digits = 2))) {
    expected <- suppressWarnings(suppressMessages(do.call(toJSON, c(list(y), a))))
    invisible(gctorture2(step = 1L))
    got <- try(suppressWarnings(suppressMessages(do.call(toJSON, c(list(y), a)))), silent = TRUE)
    invisible(gctorture2(step = 0L))
    junk <- lapply(1:3000, function(i) paste0(strrep(sample(letters, 1), sample(1:120, 1)), i))
    check(identical(got, expected), paste("gctorture: toJSON() of the new cases with", deparse(a)))
  }
  p <- tempfile(fileext = ".ndjson")
  stream_out(x$d, p, prefix = "\036", digits = 3)
  expected <- readLines(p)
  invisible(gctorture2(step = 1L))
  got <- try(stream_out(x$d, p, prefix = "\036", digits = 3), silent = TRUE)
  invisible(gctorture2(step = 0L))
  check(!inherits(got, "try-error") && identical(readLines(p), expected), "gctorture: stream_out() with prefix")
  unlink(p)
}

if (length(failures)) {
  stop(length(failures), " failure(s):\n  ", paste(failures, collapse = "\n  "), call. = FALSE)
}
