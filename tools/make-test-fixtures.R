# Regenerates tests/fixtures/v0.1.2.rds: inputs together with the results that
# the released glazelite 0.1.2 gives for them. tests/regression.R checks that
# later versions still give the same results, apart from the one intended
# change that it describes.
#
# Usage (from the package root), with glazelite 0.1.2 installed in <lib>:
#   Rscript tools/make-test-fixtures.R <lib>
#
# Inputs on which 0.1.2 is known to be wrong are left out: strings with
# control characters other than \b \f \n \r \t (0.1.2 dropped them or failed),
# and documents nested more than 256 levels deep (0.1.2 rejected them).
#
# This directory is listed in .Rbuildignore and is not part of the built
# package.

args <- commandArgs(trailingOnly = TRUE)
library(glazelite, lib.loc = if (length(args)) args[[1]] else NULL)
stopifnot(packageVersion("glazelite") == "0.1.2")
set.seed(20261212)
failed <- function() structure("ERROR", class = "fixture_error")
try1 <- function(expr) tryCatch(expr, error = function(e) failed())

## ---- reader inputs ---------------------------------------------------------
nums <- c("0", "-0", "1e2", "1E+2", "1e-2", "100e-2", "1.0", "1.5e300", "1e400", "-1e400", "1e-400", "2147483647",
          "2147483648", "-2147483648", "-2147483647", "9007199254740993", "12345678901234567890", "0.1", "1.", ".5",
          "01", "+1", "1e", "1e+", "-", "--1", "0x10", "1_000", "NaN", "Infinity", "-Infinity", "1.e5", "0e0",
          "0.0e-0", "-0.0", "1e5", "1E5", "1e+5", "12e3", "-12e3", "2e9", "3e9", "1e10", "123456789012", "0.5e1",
          "5e-1", "10e-1", "1.0e2", "00", "-01", "1.2.3", "1e2e3", "1e2.5", "0.", "-.5", "1 2", "4.9e-324", "5e-324",
          "1.7976931348623157e308", "1.7976931348623159e308", "123e-2", "-2147483649", "1e0", "1e00", "1e-0")
strs <- c('""', '"a"', '"\\""', '"\\\\"', '"\\/"', '"\\b\\f\\n\\r\\t"', '"\\u0041"', '"\\u00e9"', '"\\u2603"',
          '"\\ud83d\\ude00"', '"\\ud83d"', '"\\ude00"', '"\\ud83d\\u0041"', '"\\u0000"', '"a\\u0000b"', '"\\x41"',
          '"\\u12"', '"\\u12G4"', '"\\U0041"', '"\\"', '"abc', 'abc"', "\"a\tb\"", "\"a\nb\"", "\"\x7f\"",
          "\"é\"", "\"☃ snow\"", "\"\U0001F600\"", "\"\xff\"", "\"\xc3\"", "\"\xc0\x80\"", "\"\xe2\x98\"",
          "\"\xed\xa0\x80\"", "\"\xf4\x90\x80\x80\"", "\"caf\xc3\xa9 \\n ok\"", "\"\xc3\\n\xa9\"", "﻿[1]",
          '"\\u0080"', '"\\u07ff"', '"\\u0800"', '"\\uffff"', '"\\udbff\\udfff"', '"\\ud800\\udc00"', '"\\ud800\\ud800"')
for (n in c(6:9, 14:18, 30:34, 62:66, 127:129, 4095:4097)) {
  s <- strrep("a", n)
  strs <- c(strs, sprintf('"%s"', s), sprintf('"%s\\n"', s), sprintf('"%sé"', s), sprintf('"%s', s),
            sprintf('"%s\x01"', s), sprintf('"%s\\"%s"', s, s))
}
lits <- c("true", "false", "null", "tru", "True", "nul", "null ", " null", "nulll", "truefalse", "t", "falsee", "NULL")
structs <- c("[", "]", "[]", "[ ]", "{}", "{ }", "[1,]", "[,1]", "[1 2]", "{", "}", '{"a"}', '{"a":}', '{"a":1,}', "{a:1}",
             "{'a':1}", "[1]]", "[1],", "[[]]", "[{}]", "[[],[]]", "[{},{}]", '{"a":{}}', '{"a":[]}', "[null]", "[null,null]",
             "[1,null]", "[null,1]", "[null,1.5]", "[null,true]", '[null,"a"]', "[1,2.5]", "[2.5,1]", "[1,true]", '[1,"a"]',
             "[true,1]", '["a",1]', "[1,[2]]", "[[1],2]", "[1,{}]", "[{},1]", "\t[1]\r\n", "\f[1]", "[1]\f", " [1]",
             "[1]//c", "[1] /* c */", "[1,2] x", "", " ", "\n", '{"a":1,"a":2}', '{"a":1,"b":2,"a":3}', '{"":1}', '{"":1,"":2}',
             '[{"a":1},{"a":2}]', '[{"a":1},{"b":2}]', '[{"a":1,"b":"x"},{"b":"y","a":2}]', '[{"a":1},{"a":2.5}]',
             '[{"a":2.5},{"a":1}]', '[{"a":1},{"a":true}]', '[{"a":1},{"a":"x"}]', '[{"a":null},{"a":null}]',
             '[{"a":null},{"a":1}]', '[{"a":1},{"a":null},{"a":3}]', '[{"a":[1]},{"a":[2]}]', '[{"a":{"b":1}},{"a":{"b":2}}]',
             '[{"a":1},2]', '[{"a":1},null]', '[null,{"a":1}]', '[{"a":1},{}]', '[{},{"a":1}]', '[{"a":3000000000},{"a":1}]',
             '[{"a":1},{"a":3000000000}]', '[{"a":1e2},{"a":1}]', '[{"a":"x"},{"a":null},{"b":true}]', "[[1,2],[3,4]]",
             "[[1,2],[3]]", "[[1],[2]]", "[[1,null],[3,4]]", '[["a","b"],["c","d"]]', "[[true,false],[true,true]]",
             "[[1,2],[true,false]]", '[[1,"a"],[2,"b"]]', "[[null,null],[null,null]]", "[[[1,2],[3,4]],[[5,6],[7,8]]]",
             "[[[1,2],[3,4]],[[5,6],[7]]]", "[[1,2],null]", '[[{"a":1}],[{"a":2}]]', "[[[1],[2]],[[3],[4]]]", "[[1,2,3]]",
             "[[[[1,2]]]]", "[[1,2],[3,4.5]]", "[[1.5,2],[3,4]]", "[[1,2],[3,4]]]", "[[1,2],[3,4]", "[[1,2],[3,4,]]",
             "[[1,2] [3,4]]", "[[3000000000,1],[2,3]]", "[[1,2],[3,3000000000]]", '{"m":[[1,2],[3,4]],"v":[1,2],"d":[{"a":1}]}',
             "[[1e2,2],[3,4]]", "[[],[1]]", "[[1],[]]")
big <- c(
  paste0("[", paste(seq_len(5000), collapse = ","), "]"),
  paste0("[", paste(seq_len(5000) / 8, collapse = ","), "]"),
  paste0("[", paste(ifelse(seq_len(9000) %% 2 == 0, seq_len(9000), sprintf('"s%d"', seq_len(9000))), collapse = ","), "]"),
  paste0("[", paste(sprintf('{"id":%d,"u":[%d]}', 1:5000, 1:5000), collapse = ","), "]"),
  paste0("[", paste(sprintf('{"id":%d,"s":"item-%d","x":%s,"f":%s}', 1:3000, 1:3000 %% 700, format(1:3000 / 7, digits = 17), c("true", "false", "null")), collapse = ","), "]"),
  paste0("[", paste(sprintf('{"id":%d,"uniq":"%s"}', 1:600, vapply(1:600, function(i) paste(sample(letters, 70, TRUE), collapse = ""), "")), collapse = ","), "]"),
  paste0("{", paste(sprintf('"k%d":%d', 1:300, 1:300), collapse = ","), "}"),
  paste0("{", paste(sprintf('"k%d":%d', c(1:20, 5, 20, 1), 1:23), collapse = ","), "}"),
  paste0("[", paste(sprintf("{%s}", vapply(1:12, function(i) paste(sprintf('"c%d":%d', 1:300, i), collapse = ","), "")), collapse = ","), "]"),
  paste0("[", paste(sprintf("[%s]", vapply(1:300, function(i) paste(i * 1:40, collapse = ","), "")), collapse = ","), "]"),
  paste0("[", paste(sprintf('["%s","b%d"]', vapply(1:300, function(i) strrep("m", 60 + i %% 10), ""), 1:300), collapse = ","), "]"),
  paste0(strrep("[", 200), strrep("]", 200)), paste0(strrep('{"a":', 200), "1", strrep("}", 200)))
for (k in 15:18) {
  big <- c(big, paste0("{", paste(sprintf('"k%d":"v%d"', seq_len(k), seq_len(k)), collapse = ","), "}"),
           paste0("[", paste(rep(paste0("{", paste(sprintf('"k%d":[%d]', seq_len(k), seq_len(k)), collapse = ","), "}"), 3), collapse = ","), "]"))
}
rand_string <- function() {
  pool <- c(letters, LETTERS, 0:9, " ", "_", "-", "\\n", "\\t", "\\\"", "\\\\", "\\u00e9", "\\u2603", "é", "☃", "\U0001F600", "/", "\\/")
  paste0('"', paste(sample(pool, sample(c(0:12, 20, 70, 200), 1), TRUE), collapse = ""), '"')
}
rand_number <- function() {
  switch(sample(6, 1), as.character(sample(-1000:1000, 1)), format(rnorm(1) * 10^sample(-5:8, 1), digits = sample(1:17, 1)),
         as.character(sample(c(2147483647, 2147483648, -2147483648, 1e15, 0), 1)), sprintf("%de%d", sample(1:99, 1), sample(-5:5, 1)),
         format(runif(1), digits = 17), sprintf("%.3f", runif(1, -1e4, 1e4)))
}
rand_ws <- function() if (runif(1) < 0.15) sample(c(" ", "\n", "\t", "  ", "\r\n"), 1) else ""
rand_record <- function(depth, n = sample(1:5, 1)) {
  # Keys are unique within a record: duplicate keys are tested separately.
  pool <- c("id", "name", "x", "y", "flag", "tags", "ké", "a b", "", "long_key_name_number_one")
  keys <- if (n > length(pool)) paste0("key", seq_len(n)) else sample(pool, n)
  paste0("{", rand_ws(), paste(sprintf("%s%s:%s%s", sprintf('"%s"', keys), rand_ws(), rand_ws(), vapply(keys, function(k) rand_value(depth + 1), "")), collapse = ","), rand_ws(), "}")
}
rand_value <- function(depth) {
  kind <- sample(if (depth >= 4) 1:5 else 1:9, 1)
  if (kind == 1) return(sample(c("true", "false"), 1))
  if (kind == 2) return("null")
  if (kind <= 4) return(rand_number())
  if (kind == 5) return(rand_string())
  n <- sample(c(0:6, 17, 40), 1, prob = c(1, 3, 3, 3, 2, 2, 2, 0.5, 0.3))
  if (kind <= 7) {
    g <- sample(1:5, 1)
    gen <- function() switch(g, rand_number(), rand_string(), sample(c("true", "false", "null"), 1), rand_record(depth), rand_value(depth + 1))
    return(paste0("[", rand_ws(), paste(vapply(seq_len(n), function(i) gen(), ""), collapse = paste0(",", rand_ws())), rand_ws(), "]"))
  }
  rand_record(depth, n)
}
randoms <- vapply(1:700, function(i) rand_value(0), "")
randoms <- randoms[nchar(randoms, "bytes") < 6000]
mutate <- function(s) {
  b <- charToRaw(s); i <- sample(length(b), 1)
  out <- switch(sample(4, 1), rawToChar(b[-i]),
                rawToChar(append(b, charToRaw(sample(c(",", "]", "}", "\"", "\\", "[", "{", "0", "e", "-", ".", ":", " "), 1)), i)),
                { b[i] <- charToRaw(sample(c(",", "]", "}", "\"", "x", "1", " "), 1)); rawToChar(b) },
                rawToChar(b[seq_len(max(0, length(b) - sample(1:3, 1)))]))
  Encoding(out) <- "UTF-8"
  out
}
mutants <- vapply(sample(randoms[nchar(randoms, "bytes") > 3 & nchar(randoms, "bytes") < 400], 500, TRUE), mutate, "", USE.NAMES = FALSE)
reader_inputs <- unique(c(nums, paste0("[", nums, "]"), paste0("[1.5,", nums, "]"), paste0('{"a":', nums, "}"), paste0("[", nums, ",", rev(nums), "]"),
                          strs, paste0("[", strs, "]"), paste0("{", strs, ":1}"), paste0('[{"k":', strs, '},{"k":"z"}]'),
                          lits, paste0("[", lits, "]"), structs, big, randoms, mutants))
parse1 <- function(s, flags) .Call(get("glazelite_from_json", asNamespace("glazelite")), s, flags[1], flags[2], flags[3])
flag_sets <- list(c(TRUE, TRUE, TRUE), c(FALSE, FALSE, FALSE), c(TRUE, FALSE, TRUE), c(TRUE, TRUE, FALSE))
reader <- list(inputs = reader_inputs, flags = flag_sets,
               results = lapply(flag_sets, function(f) lapply(reader_inputs, function(s) try1(parse1(s, f)))))

nd_sets <- list(
  sprintf('{"id":%d,"s":"r%d","x":%s}', 1:300, 1:300, 1:300 / 3), c('{"a":1}', "", "   ", '{"a":2}', '{"b":"z","a":3.5}'), c("1", "2", "3"), c("1", "2.5", "null"),
  c('"a"', '"b"', "null"), c("true", "false"), c("[1,2]", "[3,4]"), c("[1,2]", "[3]"), c("[1,2]", "[3,4]", "5"), c('{"a":1}', "[1]", "2"),
  c('{"a":1}', '{"a":"x"}'), c('{"a":[1]}', '{"a":[2,3]}'), c('{"a":1}', "{}"), c("{}", "{}"), character(), c("", " "), c('{"a":1} ', ' {"a":2}'),
  c("[[1,2],[3,4]]", "[[5,6],[7,8]]"), sprintf('{"k%d":%d}', 1:40, 1:40), c('{"a":"é"}', '{"a":"\\u00e9"}'), c("null", "null"),
  c("null", '{"a":1}'), c('{"a":null}', '{"a":null}'), c("1", "[2]"), c("3000000000", "1"), sprintf('"%s%d"', strrep("S", 70), 1:40))
nd_flags <- list(c(TRUE, TRUE, TRUE), c(TRUE, FALSE, TRUE), c(FALSE, FALSE, FALSE))
ndjson <- list(inputs = nd_sets, flags = nd_flags, results = lapply(nd_flags, function(f) lapply(nd_sets, function(l)
  try1(stream_in(textConnection(l), simplifyVector = f[1], simplifyDataFrame = f[2], simplifyMatrix = f[3])))))

## ---- writer inputs ---------------------------------------------------------
rand_chr <- function(n) vapply(seq_len(n), function(i) {
  pool <- c(letters, " ", "\"", "\\", "/", "\n", "\t", "\r", "\x7f", "é", "☃", "\U0001F600", "<", ">", "&", "'")
  s <- paste(sample(pool, sample(c(0:10, 63:66, 300), 1, prob = c(rep(1, 11), rep(0.2, 4), 0.1)), TRUE), collapse = "")
  Encoding(s) <- "UTF-8"
  s
}, "")
bits <- function(n) { x <- suppressWarnings(readBin(as.raw(sample(0:255, 8 * n, TRUE)), "double", n)); x[is.finite(x)] }
dbl_pool <- c(0, -0, 1, -1, 0.1, 0.5, 1 / 3, 2 / 3, pi, exp(1), 1e-5, 1e-7, 123456.789, 1e15, 1e16, 1e17, 1e21, 1e22, 2^31, 2^53, 2^53 + 2, 2^63, 1e300,
              1.7976931348623157e308, 4.9e-324, 2.2250738585072014e-308, 1e-320, 0.3, 0.1 + 0.2, 1e23, 9.999999999999999e22, 1.5, 2.5, 100, 1e5, 1e6, 1e7,
              10^(-30:30), 10^(-30:30) * 1.2345678901234567, bits(600), rnorm(300), runif(300) * 10^sample(-12:20, 300, TRUE), round(rnorm(100), 2),
              sample(1e6, 100) / 100, as.numeric(sample(-1e6:1e6, 100)))
vec <- function(type, n) switch(type,
  int = sample(c(NA, -2147483647L, 2147483647L, 0L, sample(-1000:1000, 20)), n, TRUE),
  dbl = sample(c(NA, NaN, Inf, -Inf, sample(dbl_pool, 30)), n, TRUE),
  lgl = sample(c(TRUE, FALSE, NA), n, TRUE),
  chr = { x <- rand_chr(n); if (n) x[sample(n, 1)] <- NA; x },
  fct = factor(sample(c("a", "b \"q\"", NA), n, TRUE), levels = c("z", "a", "b \"q\"")),
  date = as.Date(sample(c(NA, -800000, -1, 0, 19000:20500), n, TRUE), origin = "1970-01-01"),
  time = as.POSIXct(sample(c(NA, 0, 1.7e9 + 0:5 * 86399.5), n, TRUE), origin = "1970-01-01", tz = "UTC"))
types <- c("int", "dbl", "lgl", "chr", "fct", "date", "time")
rand_df <- function(n = sample(c(0, 1, 2, 5, 40), 1)) {
  k <- sample(1:5, 1)
  d <- as.data.frame(setNames(lapply(sample(types, k, TRUE), vec, n), paste0("c", seq_len(k))), stringsAsFactors = FALSE)
  if (n > 0 && runif(1) < 0.3) d$m <- matrix(sample(dbl_pool, n * 2), n)
  if (n > 0 && runif(1) < 0.3) d$l <- lapply(seq_len(n), function(i) if (i %% 3 == 0) NULL else vec(sample(types[1:4], 1), sample(0:3, 1)))
  if (n > 0 && runif(1) < 0.2) d$nested <- data.frame(u = vec("dbl", n), v = vec("chr", n), stringsAsFactors = FALSE)
  if (n > 0 && runif(1) < 0.2) rownames(d) <- paste0("row", seq_len(n))
  d
}
rand_obj <- function(depth = 0) {
  k <- sample(if (depth >= 3) 1:4 else 1:9, 1)
  if (k <= 4) return(vec(sample(types, 1), sample(c(0, 1, 1, 2, 7), 1)))
  if (k == 5) return(rand_df())
  if (k == 6) {
    d <- sample(list(3L, c(2L, 3L), c(2L, 1L, 3L), c(2L, 0L), c(1L, 1L, 1L, 2L)), 1)[[1]]
    return(array(vec(sample(types[1:5], 1), prod(d)), d))
  }
  if (k == 7) return(sample(list(NULL, I(1), I("a"), unbox(2L), unbox("u"), unbox(NA), list(), structure(list(), names = character())), 1)[[1]])
  n <- sample(0:5, 1)
  x <- lapply(seq_len(n), function(i) rand_obj(depth + 1))
  if (n && runif(1) < 0.6) names(x) <- sample(c("a", "b", "", "ké", "with \"quote\"", "n\nl"), n, TRUE)
  x
}
objects <- c(list(dbl_pool, as.integer(c(NA, -2147483647L, 2147483647L, 0L, 1:300)), rand_chr(200), c(TRUE, NA, FALSE), head(mtcars, 10),
                  iris[c(1:3, 51:53, 101:103), ], head(mtcars, 0), list(a = dbl_pool[1:50], b = list(c = rand_chr(20))), matrix(dbl_pool[1:60], 6),
                  array(1:24, c(2, 3, 4)), strrep("x\ty\"z\\é", 1200), c(strrep("a", 4096), strrep("b", 4097), strrep("\n", 5000))),
             lapply(1:260, function(i) rand_obj()))
option_sets <- list(list(), list(auto_unbox = TRUE), list(na = "string"), list(digits = 4), list(digits = 0), list(digits = I(3)),
                    list(digits = 12, always_decimal = TRUE), list(pretty = TRUE), list(pretty = 4, auto_unbox = TRUE), list(always_decimal = TRUE),
                    list(dataframe = "columns"), list(dataframe = "values", na = "string"), list(factor = "integer", Date = "epoch", POSIXt = "epoch"),
                    list(POSIXt = "ISO8601", UTC = TRUE), list(POSIXt = "mongo", null = "null"), list(rownames = FALSE, dataframe = "columns", pretty = 2),
                    list(rownames = TRUE), list(null = "null", auto_unbox = TRUE, na = "string", digits = 2))
writer <- list(objects = objects, options = option_sets,
               results = lapply(option_sets, function(o) lapply(objects, function(x) try1(as.character(do.call(toJSON, c(list(x), o)))))))

dir.create(file.path("tests", "fixtures"), recursive = TRUE, showWarnings = FALSE)
out <- file.path("tests", "fixtures", "v0.1.2.rds")
saveRDS(list(version = "0.1.2", reader = reader, ndjson = ndjson, writer = writer), out, compress = "xz")
cat(sprintf("%s: %d reader inputs, %d NDJSON sets, %d objects x %d option sets, %.0f KB\n", out, length(reader_inputs), length(nd_sets),
            length(objects), length(option_sets), file.size(out) / 1024))
