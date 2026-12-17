# serializeJSON(), unserializeJSON(), the base64 functions and the gzjson
# functions: exact expected text, differential tests against jsonlite where
# it is installed, and round trips between the two packages.
library(glazelite)

problems <- character()
# `ok` is evaluated here, so that an unexpected error counts as a failure of
# that check instead of ending the script.
check <- function(ok, what) {
  passed <- tryCatch(isTRUE(ok), error = function(e) FALSE)
  if (!passed) problems <<- c(problems, what)
}
error_text <- function(expr) tryCatch({ expr; NA_character_ }, error = conditionMessage)
txt <- function(x, ...) as.character(serializeJSON(x, ...))
has_jsonlite <- requireNamespace("jsonlite", quietly = TRUE)

## ---- base64: needs no JSON code, so it runs on every build ----------------
check(identical(base64_enc(charToRaw("Hello, world!")), "SGVsbG8sIHdvcmxkIQ=="), "base64_enc of raw")
check(identical(base64_enc("Hello, world!"), "SGVsbG8sIHdvcmxkIQ=="), "base64_enc of a string")
check(identical(base64_enc(c("a", "b")), "YQpi"), "base64_enc joins strings with newlines")
check(identical(base64_enc(NA_character_), "TkE="), "base64_enc of NA encodes the text NA")
check(identical(base64_enc(NULL), NA_character_), "base64_enc(NULL) is NA")
check(identical(base64_enc(character()), ""), "base64_enc of no strings")
check(identical(base64_enc(raw()), ""), "base64_enc of no bytes")
check(identical(error_text(base64_enc(1:3)), "is.raw(input) is not TRUE"), "base64_enc of integers")
check(identical(error_text(base64_enc(list())), "is.raw(input) is not TRUE"), "base64_enc of a list")
# A new line after every 72 characters of full groups; none at the end of
# a partial group, so that 54 bytes end with a newline and 55 do not.
b54 <- base64_enc(as.raw(0:53))
check(identical(b54, "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8gISIjJCUmJygpKissLS4vMDEyMzQ1\n"), "base64_enc of 54 bytes")
check(identical(base64_enc(as.raw(0:54)), paste0(b54, "Ng==")), "base64_enc of 55 bytes")
check(identical(base64_enc(as.raw(0:107)), paste0(b54, "Njc4OTo7PD0+P0BBQkNERUZHSElKS0xNTk9QUVJTVFVWV1hZWltcXV5fYGFiY2RlZmdoaWpr\n")),
      "base64_enc of 108 bytes")
check(identical(base64url_enc(as.raw(c(251, 255))), "-_8"), "base64url_enc alphabet and no padding")
check(identical(base64url_enc("hello??>"), "aGVsbG8_Pz4"), "base64url_enc of a string")
check(identical(base64url_enc(NULL), NA_character_), "base64url_enc(NULL)")
check(identical(base64url_enc(as.raw(0:54)), paste0(b54, "Ng")), "base64url_enc keeps line breaks")

hello <- charToRaw("hello")
decodes <- list(
  # input, expected result (raw) or NULL for jsonlite's error
  list("aGVsbG8=", hello), list("aGVs\nbG8=", hello), list("aGV sbG8=", hello),
  list("aGVs\r\n\tbG8=", hello), list(c("aGVs", "bG8="), hello),
  list(charToRaw("aGVsbG8="), hello), list("", raw()), list("\n\n", raw()),
  list(character(), raw()), list("-_-_", raw()),
  list("aGVsbG8", NULL), list("a$b=", NULL), list("a", NULL), list("ab", NULL),
  list("abc", NULL), list("YW=Jj", NULL), list("=", NULL), list(NA_character_, NULL),
  # jsonlite's padding rule looks only at the last group of four.
  list("====", as.raw(0)), list("ab=c", as.raw(0x69)), list("Y===", as.raw(0x60)),
  list("YQ==YQ==", as.raw(c(0x61, 0, 0, 0x61))), list("YWJjZA=\nA", charToRaw("abcd")),
  list("aGVsbG8=aGVsbG8=", c(hello, as.raw(0), hello))
)
for (d in decodes) {
  got <- tryCatch(base64_dec(d[[1]]), error = conditionMessage)
  expected <- if (is.null(d[[2]])) "Error in base64 decode" else d[[2]]
  check(identical(got, expected), paste("base64_dec of", deparse(d[[1]])))
}
check(identical(error_text(base64_dec(NULL)), "is.raw(input) is not TRUE"), "base64_dec(NULL)")
check(identical(error_text(base64_dec(NA)), "is.raw(input) is not TRUE"), "base64_dec(NA)")
check(identical(base64url_dec("-_8"), as.raw(c(251, 255))), "base64url_dec")
check(identical(base64url_dec(c("aGVs", "bG8")), charToRaw("hel")), "base64url_dec uses the first string only")
# jsonlite decodes the hexadecimal text of the first byte ("2d" for "-").
check(identical(base64url_dec(charToRaw("-_8")), as.raw(c(251, 255))), "base64url_dec of raw decodes its bytes as text")
check(identical(base64url_dec(raw()), raw()), "base64url_dec of no bytes")
check(identical(base64url_dec("a\r\nGVsbG8"), hello), "base64url_dec ignores line breaks for the padding")
check(identical(error_text(base64url_dec("YW Jj")), "Error in base64 decode"), "base64url_dec counts a space for the padding")
check(identical(base64url_dec(""), raw()), "base64url_dec of an empty string")
check(identical(error_text(base64url_dec("\u00e9QQ")), "Error in base64 decode"), "base64url_dec counts characters, not bytes, for the padding")
set.seed(1)
for (n in c(0:70, 160:164, 1000)) {
  r <- as.raw(sample(0:255, n, TRUE))
  check(identical(base64_dec(base64_enc(r)), r), sprintf("base64 round trip of %d bytes", n))
  check(identical(base64url_dec(base64url_enc(r)), r), sprintf("base64url round trip of %d bytes", n))
}

## ---- serializeJSON(): exact text (runs on every build) -----------------------
node <- function(type, value, attributes = "{}") {
  sprintf('{"type":"%s","attributes":%s,"value":%s}', type, attributes, value)
}
exact <- list(
  list(NULL, '{"type":"NULL"}'),
  list(1:3, node("integer", "[1,2,3]")),
  list(c(1.5, NA, NaN, Inf, -Inf, -0), node("double", '[1.5,"NA","NaN","Inf","-Inf",-0]')),
  list(c(TRUE, NA, FALSE), node("logical", "[true,null,false]")),
  list(c("a", NA, paste0("\"\\/\n\t\001", "\u00e9")), node("character", '["a",null,"\\"\\\\/\\n\\t\\u0001\u00e9"]')),
  list(NA_integer_, node("integer", '["NA"]')),
  list(numeric(), node("double", "[]")),
  list(as.raw(1:5), node("raw", '"AQIDBAU="')),
  list(as.raw(0:54), node("raw", paste0('"', sub("\n", "\\\\n", b54), 'Ng=="'))),
  list(complex(real = 1:2, imaginary = c(0.5, NA)), node("complex", '["1+0.5i","NA"]')),
  list(c(a = 1, b = 2), node("double", "[1,2]", sprintf('{"names":%s}', node("character", '["a","b"]')))),
  list(factor(c("a", "b", NA)), node("integer", '[1,2,"NA"]', sprintf('{"levels":%s,"class":%s}',
       node("character", '["a","b"]'), node("character", '["factor"]')))),
  list(list(1, NULL), node("list", sprintf('[%s,{"type":"NULL"}]', node("double", "[1]")))),
  list(data.frame(x = 1:2), node("list", sprintf("[%s]", node("integer", "[1,2]")),
       sprintf('{"names":%s,"class":%s,"row.names":%s}', node("character", '["x"]'),
               node("character", '["data.frame"]'), node("integer", "[1,2]")))),
  list(function(x, y = 2) x + y, node("closure", sprintf('[%s,%s,%s]', node("symbol", '[""]'), node("double", "[2]"),
       node("language", '["x + y"]')), sprintf('{"names":%s}', node("character", '["x","y",""]')))),
  list(quote(a + b), node("language", '["a + b"]')),
  list(as.name("foo"), node("symbol", '["foo"]')),
  list(expression(1 + 2), node("expression", '["1 + 2"]')),
  list(new.env(), node("environment", "{}")),
  list(asNamespace("stats"), node("namespace", sprintf('{"name":"stats","version":"%s"}', getRversion()))),
  list(1e-20, node("double", "[1e-20]")),
  list(123456789012, node("double", "[123456789012]"))
)
for (e in exact) {
  got <- tryCatch(txt(e[[1]]), error = conditionMessage)
  check(identical(got, e[[2]]), paste("serializeJSON:", e[[2]]))
}
check(identical(class(serializeJSON(1)), c("glazelite_json", "json")), "class of serializeJSON()")
check(identical(Encoding(txt("\u00e9")), "UTF-8"), "non-ASCII serializeJSON() text is marked as UTF-8")
# 1e-300 and 1e300 as hex literals: R reads decimal literals with large
# exponents inexactly where long double is double (arm64 macOS), and the
# expected text below is that of the correctly rounded doubles.
x <- c(pi, 1 / 3, 1e10, 123456.5, 0.05, 2.5, -0.4, 0.95, 0x1.56e1fc2f8f359p-997, 0x1.7e43c8800759cp+996)
digit_cases <- list(
  list(8, "[3.14159265,0.33333333,10000000000,123456.5,0.05,2.5,-0.4,0.95,1e-300,1.0000000000000001e+300]"),
  list(0, "[3,0,1e+10,123456,0,2,-0,1,1e-300,1.0000000000000001e+300]"),
  list(1, "[3.1,0.3,10000000000,123456.5,0,2.5,-0.4,1,1e-300,1.0000000000000001e+300]"),
  list(NA, "[3.14159265358979,0.333333333333333,10000000000,123456.5,0.05,2.5,-0.4,0.95,1e-300,1e+300]"),
  list(I(3), "[3.14,0.333,1e+10,1.23e+05,0.05,2.5,-0.4,0.95,1e-300,1e+300]"),
  list(I(17), "[3.1415926535897931,0.33333333333333331,10000000000,123456.5,0.050000000000000003,2.5,-0.40000000000000002,0.94999999999999996,1e-300,1.0000000000000001e+300]"),
  list(12, "[3.14159265359,0.3333333333333,10000000000,123456.5,0.05,2.5,-0.4,0.95,1e-300,1.0000000000000001e+300]"),
  list(-1, "[3,0.3,1e+10,1.2346e+05,0.05,2,-0.4,0.9,1e-300,1.0000000000000001e+300]")
)
for (d in digit_cases) {
  got <- tryCatch(txt(x, digits = d[[1]]), error = conditionMessage)
  check(identical(got, node("double", d[[2]])), paste("serializeJSON digits =", deparse(d[[1]])))
}
# Exact ties go to the even digit and subnormal numbers keep their value, on
# every platform (see tests/parity-writer.R).
x <- c(2.5, 0.125, 2147483648.5, .Machine$double.xmin * .Machine$double.eps, .Machine$double.xmin / 2)
check(identical(txt(x, digits = I(1)), node("double", "[2,0.1,2e+09,5e-324,1e-308]")), "serializeJSON rounds ties to even, one digit")
check(identical(txt(x, digits = I(2)), node("double", "[2.5,0.12,2.1e+09,4.9e-324,1.1e-308]")), "serializeJSON rounds ties to even, two digits")
check(identical(txt(x, digits = 0), node("double", "[2,0,2147483648,5e-324,1e-308]")), "serializeJSON rounds ties to even, digits = 0")
check(identical(txt(list(a = 1:2, b = list()), pretty = TRUE), paste(
  '{', '  "type": "list",', '  "attributes": {', '    "names": {', '      "type": "character",',
  '      "attributes": {},', '      "value": ["a", "b"]', '    }', '  },', '  "value": [', '    {',
  '      "type": "integer",', '      "attributes": {},', '      "value": [1, 2]', '    },', '    {',
  '      "type": "list",', '      "attributes": {},', '      "value": []', '    }', '  ]', '}', sep = "\n")),
  "serializeJSON pretty = TRUE")
check(identical(txt(1:2, pretty = -1), '{\n\t"type": "integer",\n\t"attributes": {},\n\t"value": [1, 2]\n}'), "serializeJSON pretty with tabs")
check(identical(txt(1:2, pretty = 0), '{\n"type": "integer",\n"attributes": {},\n"value": [1, 2]\n}'), "serializeJSON pretty = 0")
check(identical(txt(1:2, pretty = NA), node("integer", "[1,2]")), "serializeJSON pretty = NA is compact")
check(!is.na(error_text(serializeJSON(1, pretty = 20))), "serializeJSON pretty = 20 fails")
check(!is.na(error_text(serializeJSON(1, digits = "a"))), "serializeJSON digits = 'a' fails")
check(!is.na(error_text(serializeJSON(1, digits = 1:2))), "serializeJSON with two digits fails")
bytes <- "caf\xe9"
Encoding(bytes) <- "bytes"
check(identical(error_text(serializeJSON(bytes)), "strings with \"bytes\" encoding cannot be written"), "strings marked as bytes")
latin1 <- "caf\xe9"
Encoding(latin1) <- "latin1"
check(identical(txt(latin1), node("character", '["caf\u00e9"]')), "latin1 strings are written as UTF-8")
# Differences from jsonlite, on purpose: every element of an expression
# vector is written (jsonlite writes the first only and fails for none).
check(identical(txt(expression(1 + 2, b)), node("expression", '["1 + 2","b"]')), "expression vector of two")
check(identical(txt(expression()), node("expression", "[]")), "empty expression vector")
check(identical(txt(1i, digits = NA), node("complex", '["0+1i"]')), "complex numbers with digits = NA")

# A storage mode without an encoding is skipped with jsonlite's warning
# ({}), where jsonlite writes the warning text as the value.
local({
  w <- NULL
  out <- withCallingHandlers(txt(compiler::compile(quote(1))), warning = function(cond) {
    w <<- conditionMessage(cond)
    invokeRestart("muffleWarning")
  })
  check(identical(w, "No encoding has been defined for objects with storage mode bytecode and will be skipped."),
        "warning for an unknown storage mode")
  check(!grepl("No encoding", out, fixed = TRUE), "an unknown storage mode is not written as text")
})

## ---- the rest needs the JSON reader and writer --------------------------------
if (!glazelite_available()) {
  if (length(problems)) stop(paste(problems, collapse = "\n"))
  quit(save = "no", status = 0)
}

roundtrip <- function(x, digits = I(17)) unserializeJSON(serializeJSON(x, digits = digits))
# An external pointer comes back as NULL, also with attributes, without the
# warning (soon an error) of structure(NULL, ...).
local({
  p <- structure(new("externalptr"), class = "foo")
  w <- FALSE
  r <- withCallingHandlers(roundtrip(p), warning = function(cond) {
    w <<- TRUE
    invokeRestart("muffleWarning")
  })
  check(is.null(r) && !w, "an external pointer with a class reads back as NULL")
})
setClass("glazelitePoint", representation(x = "numeric", label = "character"))
setClass("glazeliteNumbers", contains = "numeric", representation(unit = "character"))
objects <- list(
  NULL, 1:3, c(1.5, NA, NaN, Inf, -Inf, -0, 0.1 + 0.2), c(TRUE, NA), c("a", NA, paste0("\"\\/\n\t\001\177", "\u00e9"), "NA", "Inf"),
  NA_integer_, as.raw(1:5), raw(), as.raw(0:200), complex(real = c(0.5, NA), imaginary = c(-2, NA)),
  c(a = 1, b = 2), factor(c("a", "b", NA)), list(1, "a", NULL), data.frame(x = 1:2, y = c("a", "b")),
  matrix(1:4, 2), array(1:24, 2:4), quote(a + b), as.name("foo"), expression(1 + 2), numeric(), character(),
  list(), Sys.Date(), as.POSIXct("2020-01-01 10:11:12.5", tz = "UTC"), as.POSIXlt("2020-01-01 10:11:12", tz = "UTC"),
  pairlist(a = 1), new("glazelitePoint", x = 1, label = "a"), new("glazeliteNumbers", 1:3, unit = "m"),
  structure(1, class = "foo"), mtcars, iris, sum, `if`, asNamespace("stats"), list(a = list(b = list(c = NULL))),
  letters, ts(1:10, start = 2000), table(c(1, 1, 2)), structure(list(), names = character()),
  structure(list(1, 2), names = c("a", NA)), list(f = function(a, ...) NULL)[[1]], quote(f(x = 1, `my var`)),
  c("\u65e5\u672c", "\U0001F600", "\u2028"), strrep("x", 100000)
)
for (i in seq_along(objects)) {
  x <- objects[[i]]
  got <- tryCatch(roundtrip(x), error = function(e) e)
  if (is.function(x)) {
    check(is.function(got) && identical(deparse(got), deparse(x)), paste("round trip of object", i))
  } else {
    check(identical(got, x), paste("round trip of object", i))
  }
}
check(identical(roundtrip(expression(1 + 2, b)), expression(1 + 2, b)), "round trip of an expression vector")
# Complex numbers are read back by R's as.complex(), which is exact on every
# platform only for short decimal text; where long double is double (arm64
# macOS) 17-digit text can come back an ulp or two off.
z <- complex(real = c(0.5, -2, 1e10, 0), imaginary = c(0.25, 3.5, -0.125, NA))
check(identical(roundtrip(z), c(z[1:3], NA_complex_)), "round trip of complex numbers")
z <- complex(real = c(1 / 3, -1e-20), imaginary = c(pi, 2 / 3))
check(isTRUE(all.equal(roundtrip(z), z, tolerance = 4 * .Machine$double.eps)), "round trip of complex numbers with 17 digits")
check(identical(roundtrip(pi, 8), 3.14159265), "digits = 8 rounds")
f <- roundtrip(function(x, y = 2) x + y)
check(identical(f(1), 3) && identical(environment(f), globalenv()), "a function is restored in the global environment")
env <- roundtrip(new.env())
check(is.environment(env) && !length(ls(env)), "an environment is restored empty")

## unserializeJSON() input
s <- serializeJSON(mtcars)
check(identical(unserializeJSON(s), mtcars), "unserializeJSON of serializeJSON text")
check(identical(unserializeJSON(strsplit(as.character(serializeJSON(1:3, pretty = TRUE)), "\n")[[1]]), 1:3),
      "unserializeJSON joins a character vector with newlines")
path <- tempfile(fileext = ".json")
writeLines(s, path)
check(identical(unserializeJSON(file(path)), mtcars), "unserializeJSON of a closed connection")
con <- file(path, "r")
check(identical(unserializeJSON(con), mtcars), "unserializeJSON of an open text connection")
close(con)
check(identical(error_text(unserializeJSON(path)), "txt must be the JSON text that serializeJSON() writes"),
      "unserializeJSON does not read a file path")
check(!is.na(error_text(unserializeJSON("[1,2]"))), "unserializeJSON of an array fails")
check(!is.na(error_text(unserializeJSON('{"a":1}'))), "unserializeJSON of an object without type fails")
check(identical(error_text(unserializeJSON(node("weird", "1"))), "Switch falling through for encode.mode: weird"),
      "unserializeJSON of an unknown type")
check(identical(unserializeJSON(node("double", '[1.5,"NaN","Inf","-Inf","NA",0.30000000000000004]')),
                c(1.5, NaN, Inf, -Inf, NA, 0.1 + 0.2)), "special numbers next to an exact double")
check(identical(unserializeJSON(node("character", '["NA","NaN",null]')), c("NA", "NaN", NA)),
      "the strings NA and NaN stay strings")
unlink(path)

## ---- gzjson -------------------------------------------------------------------
x <- list(a = 1:3, b = "x", d = data.frame(u = c(1.5, 2)))
buf <- as_gzjson_raw(x)
check(identical(buf[1:2], as.raw(c(0x78, 0x9c))), "as_gzjson_raw writes the zlib format")
check(identical(rawToChar(memDecompress(buf, "gzip")), as.character(toJSON(x))), "as_gzjson_raw compresses toJSON()")
check(identical(parse_gzjson_raw(buf), fromJSON(as.character(toJSON(x)))), "parse_gzjson_raw")
check(identical(rawToChar(memDecompress(as_gzjson_raw(x, auto_unbox = TRUE, digits = 1), "gzip")),
                as.character(toJSON(x, auto_unbox = TRUE, digits = 1))), "as_gzjson_raw passes ... to toJSON()")
check(identical(parse_gzjson_raw(buf, simplifyVector = FALSE), fromJSON(as.character(toJSON(x)), simplifyVector = FALSE)),
      "parse_gzjson_raw passes ... to fromJSON()")
b64 <- as_gzjson_b64(x)
check(identical(b64, base64_enc(buf)), "as_gzjson_b64")
check(identical(parse_gzjson_b64(b64), parse_gzjson_raw(buf)), "parse_gzjson_b64")
gz <- tempfile(fileext = ".gz")
con <- gzfile(gz, "wb")
writeBin(charToRaw('{"a":[1,2]}'), con)
close(con)
gzip_bytes <- readBin(gz, raw(), 1000)
unlink(gz)
check(identical(gzip_bytes[1:2], as.raw(c(0x1f, 0x8b))) && identical(parse_gzjson_raw(gzip_bytes), list(a = 1:2)),
      "parse_gzjson_raw reads the gzip format")
big <- data.frame(id = 1:5000, v = rep(c("aaa", "bbb"), 2500))
check(identical(parse_gzjson_b64(as_gzjson_b64(big)), big), "gzjson round trip of a data frame")

## ---- differential tests against jsonlite -------------------------------------
if (has_jsonlite) {
  jtxt <- function(x, ...) tryCatch(as.character(jsonlite::serializeJSON(x, ...)), error = function(e) NA_character_)
  # jsonlite rounds with the C library's printf. The one of Windows rounds
  # an exact tie away from zero, and jsonlite uses it where it is built with
  # clang (Windows on arm64): 2.5 with one digit is 3 there and 2 everywhere
  # else. glazelite gives 2 everywhere, as round() does. Only where jsonlite
  # rounds that way, the two texts may differ in numbers that are such ties:
  # the number, taken from glazelite's text with 17 digits (`exact`), is
  # halfway between the two results, and jsonlite's is not the smaller one
  # (with 16 or 17 digits both can be the same double).
  ties_away <- !identical(jtxt(2.5, digits = I(1)), node("double", "[2]"))
  number <- "-?[0-9]+[.]?[0-9]*(e[-+]?[0-9]+)?"
  same_text <- function(ours, theirs, exact) {
    if (identical(ours, theirs)) return(TRUE)
    if (!ties_away || anyNA(c(ours, theirs, exact))) return(FALSE)
    if (!identical(gsub(number, "#", ours), gsub(number, "#", theirs))) return(FALSE)
    tokens <- function(text) regmatches(text, gregexpr(number, text))[[1]]
    a <- tokens(theirs); b <- tokens(ours); x <- as.numeric(tokens(exact))
    if (length(a) != length(b) || length(a) != length(x)) return(FALSE)
    i <- which(a != b)
    a <- as.numeric(a[i]); b <- as.numeric(b[i])
    all(abs((a + b) / 2 - x[i]) <= 1e-14 * abs(x[i]) & abs(a) >= abs(b))
  }
  # Byte-identical text for the objects above, with several digits and
  # indentation settings. Not compared: the objects that jsonlite cannot
  # write (an empty expression vector) and those it writes differently on
  # purpose (expression vectors of more than one element, see above).
  settings <- list(list(), list(digits = NA), list(digits = 0), list(digits = 4), list(digits = I(10)),
                   list(digits = I(17)), list(digits = 12), list(pretty = TRUE), list(pretty = 3),
                   list(pretty = -2, digits = 2), list(pretty = 0))
  for (i in seq_along(objects)) {
    for (s in settings) {
      if (is.complex(objects[[i]]) && identical(s$digits, NA)) next  # jsonlite fails
      a <- tryCatch(do.call(txt, c(list(objects[[i]]), s), quote = TRUE), error = function(e) NA_character_)
      b <- do.call(jtxt, c(list(objects[[i]]), s), quote = TRUE)
      exact <- tryCatch(do.call(txt, c(list(objects[[i]]), replace(s, "digits", list(I(17)))), quote = TRUE), error = function(e) NA_character_)
      check(same_text(a, b, exact), sprintf("serializeJSON differs from jsonlite for object %d with %s", i, deparse(s)))
    }
  }
  # Numbers: every rule of jsonlite's num_to_char(), and halfway cases for
  # the rounding to decimal digits.
  set.seed(7)
  numbers <- c(0, -0, 1, -1, 0.5, 1.5, 2.5, -2.5, 0.05, 0.15, 0.25, 0.95, 0.995, 9.995, 1e-5, 1.00001e-5, 9.9999e-6,
               2147483646.5, 2147483647, 2147483647.5, -2147483646.5, 1e15, 1e16, 1e17, 1e21, 1e22, 1e300,
               .Machine$double.xmax, .Machine$double.xmin, 4.9e-324, 2^53, 2^53 + 2,
               (0:200) / 8, (0:200) / 64 + 0.5, (1:300) / 1000, rnorm(2000), rnorm(2000) * 1e6,
               runif(2000) * 10^sample(-320:308, 2000, TRUE), round(runif(1000) * 1e4) / 1e4 + 5e-5,
               suppressWarnings(readBin(as.raw(sample(0:255, 8 * 2000, TRUE)), "double", 2000)))
  numbers <- c(numbers, -numbers)
  for (d in list(8, 0, 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 15, 16, 17, 20, -1, -5, NA, 2.7,
                 I(0), I(1), I(3), I(8), I(15), I(16), I(17), I(18), I(-1))) {
    check(same_text(txt(numbers, digits = d), jtxt(numbers, digits = d), txt(numbers, digits = I(17))),
          paste("numbers differ from jsonlite with digits =", deparse(d)))
  }
  # Random objects: nested lists of atomic vectors of every type, with names
  # and other attributes. Strings that jsonlite reads back as missing values
  # ("NA", "NaN", "Inf", "-Inf") are left out, see the end of this section.
  random_atomic <- function() {
    n <- sample(c(0:5, 30), 1)
    switch(sample(8, 1),
      sample(c(TRUE, FALSE, NA), n, TRUE),
      sample(c(-5:5, NA, .Machine$integer.max, -.Machine$integer.max), n, TRUE),
      sample(c(rnorm(5), NA, NaN, Inf, -Inf, 0, -0, 1e300, 1e-300, 2^31, 0.5, 2.5, 1 / 3), n, TRUE),
      sample(c("a", "", NA, "\u00e9", "\"q\"", "\\", "\n", "\u2028", "\u65e5\u672c", "\001", "\177"), n, TRUE),
      as.raw(sample(0:255, n, TRUE)),
      complex(real = rnorm(n), imaginary = sample(c(rnorm(3), NA), n, TRUE)),
      factor(sample(c("x", "y", NA), n, TRUE)),
      as.Date("2020-01-01") + sample(c(1:5, NA), n, TRUE))
  }
  random_object <- function(depth = 0) {
    x <- if (depth > 3 || runif(1) < 0.5) {
      random_atomic()
    } else {
      x <- lapply(seq_len(sample(0:4, 1)), function(i) random_object(depth + 1))
      if (length(x) && runif(1) < 0.5) names(x) <- sample(c("a", "b", "", "x y", "\u00e9"), length(x), TRUE)
      x
    }
    if (runif(1) < 0.3) attr(x, "extra") <- random_atomic()
    if (runif(1) < 0.2 && is.atomic(x) && !is.factor(x) && length(x) == 30) dim(x) <- c(5, 6)
    if (runif(1) < 0.1 && is.atomic(x) && length(x)) x <- data.frame(v = x)
    x
  }
  # Complex numbers anywhere in x, also in attributes.
  has_complex <- function(x) {
    if (is.complex(x)) return(TRUE)
    if (!is.null(attributes(x)) && any(vapply(attributes(x), has_complex, NA))) return(TRUE)
    is.list(x) && length(x) > 0 && any(vapply(x, has_complex, NA))
  }
  set.seed(11)
  for (i in 1:400) {
    x <- random_object()
    complex_inside <- has_complex(x)
    for (s in list(list(), list(digits = I(17)), list(digits = NA, pretty = TRUE), list(digits = 2, pretty = 4))) {
      if (complex_inside && identical(s$digits, NA)) next
      a <- do.call(txt, c(list(x), s), quote = TRUE)
      b <- do.call(jtxt, c(list(x), s), quote = TRUE)
      check(identical(a, b), sprintf("random object %d differs from jsonlite with %s", i, deparse(s)))
    }
    a <- txt(x, digits = I(17))
    mine <- tryCatch(unserializeJSON(a), error = function(e) e)
    theirs <- tryCatch(suppressWarnings(jsonlite::unserializeJSON(a)), error = function(e) e)
    # Missing complex numbers: see the end of this section.
    check(identical(mine, theirs) || complex_inside, sprintf("random object %d: the two unserializeJSON() differ", i))
    check(identical(unserializeJSON(jtxt(x, digits = I(17))), mine), sprintf("random object %d: jsonlite's text read differently", i))
    # A complex number with one missing part comes back as NA_complex_.
    check(identical(mine, x) || complex_inside, sprintf("random object %d does not round-trip", i))
  }
  # Base64 against jsonlite: every length around the line length, and random
  # text with characters outside the alphabet.
  for (n in c(0:200, 54 * 20, 54 * 20 + 1, 4096)) {
    r <- as.raw(sample(0:255, n, TRUE))
    check(identical(base64_enc(r), jsonlite::base64_enc(r)), sprintf("base64_enc differs from jsonlite for %d bytes", n))
    check(identical(base64url_enc(r), jsonlite::base64url_enc(r)), sprintf("base64url_enc differs from jsonlite for %d bytes", n))
  }
  alphabet <- strsplit("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=-_ \n\r\t$", "")[[1]]
  outcome <- function(f, x) tryCatch(f(x), error = conditionMessage)
  for (i in 1:2000) {
    s <- paste(sample(alphabet, sample(0:30, 1), TRUE), collapse = "")
    check(identical(outcome(base64_dec, s), outcome(jsonlite::base64_dec, s)), paste("base64_dec differs from jsonlite for", deparse(s)))
    check(identical(outcome(base64url_dec, s), outcome(jsonlite::base64url_dec, s)), paste("base64url_dec differs from jsonlite for", deparse(s)))
  }
  for (x in list(NULL, character(), NA, NA_character_, 1:3, c("a", "b"), "\u00e9", as.raw(c(0x61, 0x47)), factor("YQ=="),
                 c("aGVs", "bG8="), "\u00e9QQ", c("YQ", "\u00e9"))) {
    for (f in c("base64_enc", "base64_dec", "base64url_enc", "base64url_dec")) {
      # base64url_dec() of raw bytes reads them as text; jsonlite decodes the
      # hexadecimal text of the first byte (tested above).
      if (f == "base64url_dec" && is.raw(x)) next
      check(identical(outcome(get(f), x), outcome(getExportedValue("jsonlite", f), x)),
            paste(f, "differs from jsonlite for", deparse(x)))
    }
  }
  # gzjson: the same compressed bytes for the same JSON text, and each reads
  # the other's.
  y <- list(a = 1:3, b = "x")
  check(identical(as_gzjson_raw(y), jsonlite::as_gzjson_raw(y)), "as_gzjson_raw differs from jsonlite")
  check(identical(as_gzjson_b64(y), jsonlite::as_gzjson_b64(y)), "as_gzjson_b64 differs from jsonlite")
  check(identical(parse_gzjson_raw(jsonlite::as_gzjson_raw(big)), big), "parse_gzjson_raw of jsonlite's output")
  check(identical(jsonlite::parse_gzjson_b64(as_gzjson_b64(big)), big), "jsonlite reads as_gzjson_b64 output")
  # (jsonlite::unserializeJSON() warns for the text "NA" of a missing
  # complex number; suppressWarnings() above keeps the output short.)
  # Remaining differences from jsonlite, each on purpose:
  # 1. Expression vectors: glazelite writes every element; jsonlite only the
  #    first, and fails for an empty one. jsonlite reads glazelite's text.
  check(identical(jsonlite::unserializeJSON(txt(expression(1 + 2, b))), expression(1 + 2, b)),
        "jsonlite reads an expression vector of two")
  check(is.na(jtxt(expression())), "jsonlite cannot write an empty expression vector")
  # 2. jsonlite reads the strings "NA", "NaN", "Inf", "-Inf" of a character
  #    vector as missing values when no other string is in it; glazelite
  #    keeps them. The text is the same.
  check(identical(txt(c("NA", "Inf")), jtxt(c("NA", "Inf"))), "text with the string NA")
  check(identical(unserializeJSON(txt(c("NA", "Inf"))), c("NA", "Inf")), "glazelite keeps the string NA")
  check(identical(jsonlite::unserializeJSON(txt(c("NA", "Inf"))), c(NA, "Inf")), "jsonlite reads the string NA as missing")
  # 3. Complex numbers with digits = NA: glazelite writes 15 significant
  #    digits; jsonlite fails.
  check(is.na(jtxt(1i, digits = NA)), "jsonlite fails for complex numbers with digits = NA")
  # 4. A missing complex number ("NA" in the text) is read as NA_complex_,
  #    whose two parts are missing; jsonlite gives 0 as the imaginary part
  #    when no other number is in the vector (as.complex(NA)), else NA.
  check(identical(unserializeJSON(node("complex", '["NA"]')), NA_complex_), "glazelite reads NA as NA_complex_")
  check(identical(jsonlite::unserializeJSON(node("complex", '["NA"]')), as.complex(NA)), "jsonlite reads a lone NA as NA+0i")
  # 5. The class: c("glazelite_json", "json") as toJSON() gives, where
  #    jsonlite gives "json".
  check(inherits(jsonlite::serializeJSON(1), "json") && inherits(serializeJSON(1), "json"), "both are of class json")
}

## ---- optional: the C++ code under gctorture -----------------------------------
# Slow, so it only runs when GLAZELITE_TEST_GCTORTURE is set.
if (nzchar(Sys.getenv("GLAZELITE_TEST_GCTORTURE"))) {
  torture <- function(f) {
    invisible(gctorture2(step = 1L))
    got <- try(f(), silent = TRUE)
    invisible(gctorture2(step = 0L))
    junk <- lapply(1:3000, function(i) paste0(strrep(sample(letters, 1), sample(1:120, 1)), i))
    identical(got, f())
  }
  long <- paste0(strrep("Z", 90), 1:3)
  small <- list(a = 1:3, s = long, f = factor(c("u", "v")), r = as.raw(0:60), d = data.frame(x = c(1.5, NA)), n = NULL)
  check(torture(function() as.character(serializeJSON(small))), "gctorture: serializeJSON")
  check(torture(function() as.character(serializeJSON(small, pretty = TRUE, digits = I(17)))), "gctorture: serializeJSON pretty")
  check(torture(function() base64_enc(as.raw(0:200))), "gctorture: base64_enc")
  check(torture(function() base64url_enc(paste(long, collapse = ""))), "gctorture: base64url_enc of a string")
  check(torture(function() base64_dec(base64_enc(as.raw(0:200)))), "gctorture: base64_dec")
  check(torture(function() base64url_dec("SGVsbG8sIHdvcmxkIQ")), "gctorture: base64url_dec")
  check(torture(function() unserializeJSON(serializeJSON(small))), "gctorture: unserializeJSON")
}

if (length(problems)) {
  stop(length(problems), " problems:\n", paste(unique(problems), collapse = "\n"))
}
