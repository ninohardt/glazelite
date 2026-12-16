# Checks that do not depend on recorded results: properties that must hold
# for any input, and regression tests for defects found in review.
library(glazelite)
# Nothing to test where the package was built without its reader and writer;
# tests/availability.R covers that build.
if (!glazelite_available()) quit(save = "no", status = 0)

problems <- character()
# `ok` is evaluated here, so that an unexpected error counts as a failure of
# that check instead of ending the script.
check <- function(ok, what) {
  passed <- tryCatch(isTRUE(ok), error = function(e) FALSE)
  if (!passed) problems <<- c(problems, what)
}
fails <- function(expr) inherits(try(expr, silent = TRUE), "try-error")
# NA when writing fails, so that the checks below report it.
json <- function(...) tryCatch(as.character(toJSON(...)), error = function(e) NA_character_)
parse_text <- function(s, ...) fromJSON(s, ...)

## ---- strings of every length around the block sizes of the scanners --------
for (n in c(0:40, 62:66, 126:130, 4094:4098)) {
  base <- strrep("a", n)
  for (s in c(base, paste0(base, "\""), paste0("\\", base), paste0(base, "\n", base), paste0(base, "é"),
              paste0("☃", base), paste0(base, "\x01"), paste0(base, "\x1f", base), paste0(base, "\U0001F600"))) {
    Encoding(s) <- "UTF-8"
    text <- json(s)
    check(validate(text), sprintf("string of %d characters is not written as valid JSON", n))
    check(identical(parse_text(text), s), sprintf("string of %d characters does not round-trip", n))
    check(identical(parse_text(json(list(s, s), auto_unbox = TRUE)), c(s, s)), sprintf("array of strings of %d characters", n))
    check(identical(names(parse_text(json(setNames(list(1L), paste0("k", s))))), paste0("k", s)), sprintf("key of %d characters", n))
  }
}
# Every control character is escaped, in short and in long strings.
for (code in c(1:31, 127)) {
  ch <- rawToChar(as.raw(code))
  for (s in c(ch, paste0("ab", ch, "cd"), paste0(strrep("x", 5000), ch))) {
    check(validate(json(s)) && identical(parse_text(json(s)), s), sprintf("control character %d does not round-trip", code))
  }
}

## ---- numbers ---------------------------------------------------------------
set.seed(42)
doubles <- c(0, 1, -1, 0.1, 1 / 3, pi, 1e-5, 1e15, 1e16, 1e21, 1e22, 2^31, 2^53, 1e300, .Machine$double.xmax, .Machine$double.xmin, 4.9e-324,
             10^(-300:300), rnorm(5000), runif(5000) * 10^sample(-300:300, 5000, TRUE),
             suppressWarnings(readBin(as.raw(sample(0:255, 8 * 4000, TRUE)), "double", 4000)))
doubles <- doubles[is.finite(doubles)]
check(identical(parse_text(json(doubles, always_decimal = TRUE)), doubles), "doubles do not round-trip exactly")
check(identical(parse_text(json(matrix(doubles[1:6000], 60), always_decimal = TRUE)), matrix(doubles[1:6000], 60)), "double matrix does not round-trip")
ints <- c(0L, 1L, -1L, .Machine$integer.max, -.Machine$integer.max, sample(-1e9:1e9, 5000))
check(identical(parse_text(json(ints)), ints), "integers do not round-trip")
check(identical(parse_text(json(c(ints[1:10], NA))), c(ints[1:10], NA)), "integers with NA do not round-trip")
check(identical(parse_text("[1, 2, 3.5, 4]"), c(1, 2, 3.5, 4)), "integers followed by a double")
check(identical(parse_text("[1, 2147483648, 3]"), c(1, 2147483648, 3)), "integer overflow inside an array")
check(identical(parse_text(paste0("[", paste(c(1:5000, 0.5), collapse = ","), "]")), c(1:5000, 0.5)), "late promotion to double")
for (bad in c("01", "-", "1.", ".5", "+1", "1e", "1e+", "0x10", "NaN", "Infinity", "-Infinity", "1.2.3", "--1", "1 2", "- 1")) {
  check(fails(parse_text(bad)) && !validate(bad), paste("invalid number accepted:", bad))
  check(fails(parse_text(paste0("[1.5,", bad, "]"))), paste("invalid number accepted in an array:", bad))
  check(fails(parse_text(paste0('[{"a":', bad, "}]"))), paste("invalid number accepted in a record:", bad))
}

## ---- containers that are larger than the parser's fixed-size fast paths ----
for (k in c(1L, 15L, 16L, 17L, 18L, 40L, 300L)) {
  keys <- sprintf("key%d", seq_len(k))
  obj <- parse_text(paste0("{", paste(sprintf('"%s":%d', keys, seq_len(k)), collapse = ","), "}"))
  check(identical(names(obj), keys) && identical(unlist(obj, use.names = FALSE), seq_len(k)), sprintf("object with %d keys", k))
  dup <- parse_text(paste0("{", paste(sprintf('"%s":%d', c(keys, keys[1]), seq_len(k + 1)), collapse = ","), "}"))
  check(identical(names(dup), keys) && identical(dup[[1]], k + 1L), sprintf("duplicate key in an object with %d keys", k))
  nested_text <- paste0("[", paste(rep(paste0("{", paste(sprintf('"%s":[%d]', keys, seq_len(k)), collapse = ","), "}"), 3), collapse = ","), "]")
  recs <- parse_text(nested_text, simplifyDataFrame = FALSE)
  check(length(recs) == 3L && identical(names(recs[[3]]), keys), sprintf("records with %d keys and nested values", k))
  recs <- parse_text(nested_text)
  check(is.data.frame(recs) && identical(dim(recs), c(3L, k)) && identical(names(recs), keys) && identical(recs[[k]], list(k, k, k)),
        sprintf("data frame with %d list columns", k))
  sub <- parse_text(paste0("[", paste(rep(paste0("{", paste(sprintf('"%s":{"v":%d}', keys, seq_len(k)), collapse = ","), "}"), 3), collapse = ","), "]"))
  check(is.data.frame(sub) && identical(names(sub), keys) && identical(sub[[k]], data.frame(v = rep(k, 3L))),
        sprintf("data frame with %d data frame columns", k))
}
mixed <- paste0("[", paste(ifelse(seq_len(20000) %% 2 == 0, seq_len(20000), sprintf('"s%d"', seq_len(20000))), collapse = ","), "]")
big <- parse_text(mixed)
check(length(big) == 20000L && identical(big[[19999]], "s19999") && identical(big[[20000]], 20000L), "list of 20000 mixed values")
nested_text <- paste0("[", paste(sprintf('{"id":%d,"u":[%d,"%s"]}', 1:12000, 1:12000, strrep("z", 70)), collapse = ","), "]")
nested <- parse_text(nested_text, simplifyDataFrame = FALSE)
check(length(nested) == 12000L && identical(nested[[12000]], list(id = 12000L, u = list(12000L, strrep("z", 70)))), "12000 records with nested values")
nested <- parse_text(nested_text)
check(is.data.frame(nested) && identical(nested$id, 1:12000) && identical(nested$u[[12000]], list(12000L, strrep("z", 70))),
      "12000 records with nested values as a data frame")

## ---- records with arrays and objects in their fields ------------------------
# Columns that change their kind late: after the first rows have fixed the
# column sizes, and where the records have to be read a second time.
n <- 5000L
late <- function(first, last, at) ifelse(seq_len(n) < at, first, last)
rows <- sprintf('{"id":%d,"a":%s,"b":%s,"c":%s,"p":%s,"q":%s}', seq_len(n),
                late(seq_len(n), sprintf("[%d,%d]", seq_len(n), seq_len(n)), 4000L),
                late(sprintf("%d.5", seq_len(n)), "[1]", 4500L),
                late(sprintf('"s%d"', seq_len(n)), '["t"]', n),
                late(sprintf('{"x":%d,"y":{"z":"%s"}}', seq_len(n), strrep("y", 66)), "7", 4800L),
                sprintf('{"x":%d,"t":["u%d"]}', seq_len(n), seq_len(n)))
big <- parse_text(paste0("[", paste(rows, collapse = ","), "]"))
check(is.data.frame(big) && identical(dim(big), c(n, 6L)), "5000 records with nested fields are a data frame")
check(identical(big$a[[3999]], 3999L) && identical(big$a[[4000]], c(4000L, 4000L)), "an integer column turns into a list column")
check(identical(big$b[[1]], 1.5) && identical(big$b[[4500]], 1L), "a double column turns into a list column")
check(identical(big$c[[4999]], "s4999") && identical(big$c[[n]], "t"), "a string column turns into a list column")
check(identical(big$p[[1]], list(x = 1L, y = list(z = strrep("y", 66)))) && identical(big$p[[4800]], 7L), "a column of objects turns into a list column")
check(is.data.frame(big$q) && identical(big$q$x, seq_len(n)) && identical(big$q$t[[n]], "u5000"), "a column of objects is a data frame with a list column")
path <- tempfile(fileext = ".ndjson")
writeLines(rows, path)
check(identical(stream_in(path), big), "the same records as NDJSON")
check(identical(stream_in(file(path), verbose = FALSE), big), "the same records from a connection")
unlink(path)
# One nested level per record field, up to the depth limit.
deep <- function(k) paste0("[", strrep('{"a":', k), "1", strrep("}", k), "]")
d <- parse_text(deep(200L))
for (i in seq_len(199L)) d <- d$a
check(identical(d, data.frame(a = 1L)), "200 nested data frames")
check(is.data.frame(parse_text(deep(999L))), "objects nested 999 deep in a record")
check(fails(parse_text(deep(1000L))), "objects nested too deep in a record are rejected")
# A record with many object fields needs no protection per column.
wide <- parse_text(paste0("[{", paste(sprintf('"k%d":{"v":[%d]}', 1:30000, 1:30000), collapse = ","), "}]"))
check(is.data.frame(wide) && ncol(wide) == 30000L && identical(wide$k30000$v, list(30000L)) &&
        identical(wide$k1, structure(list(v = list(1L)), row.names = c(NA, -1L), class = "data.frame")), "30000 data frame columns")
# Objects whose keys are data: with nestedDataFrame = FALSE the result grows
# with the input, where the data frame column has a column per key.
n_keys <- 20000L
by_key <- paste0("[", paste(sprintf('{"id":%d,"byid":{"k%d":%d}}', seq_len(n_keys), seq_len(n_keys), seq_len(n_keys)), collapse = ","), "]")
kept <- parse_text(by_key, nestedDataFrame = FALSE)
check(is.data.frame(kept) && identical(kept$id, seq_len(n_keys)) && is.list(kept$byid) && !is.data.frame(kept$byid) &&
        identical(kept$byid[[n_keys]], list(k20000 = n_keys)) && as.numeric(object.size(kept)) < 40 * nchar(by_key),
      "objects keyed by data as a list column")
small <- parse_text(paste0(substr(by_key, 1, regexpr('{"id":201,', by_key, fixed = TRUE) - 2L), "]"))
check(is.data.frame(small$byid) && identical(dim(small$byid), c(200L, 200L)) && identical(small$byid$k200[200], 200L) &&
        sum(!is.na(small$byid)) == 200L, "objects keyed by data as a data frame column")
long_keys <- sprintf("%s%d", strrep("k", 70), 1:50)
lk <- parse_text(paste0("{", paste(sprintf('"%s":{"v":[%d,"x"]}', long_keys, 1:50), collapse = ","), "}"))
check(identical(names(lk), long_keys), "keys longer than 64 characters")

# Arrays of records inside arrays of records, where every level has to be
# read twice: as a list after all (a), with a number column that becomes a
# list column (b), or with a column of objects that does (c). Reading every
# level twice at every level would double the time with each level, so 150
# levels finish only if results are reused. What comes back for the inner
# array must be what it gives when it is read on its own.
nest <- function(k, level, innermost) { x <- innermost; for (i in seq_len(k)) x <- sprintf(level, x); x }
shapes <- list(a = c('[{"b":%s,"a":1},{"a":"x"}]', "[]"),
               b = c('[{"b":%s,"a":1.5},{"a":[]}]', "[]"),
               c = c('[{"r":{"c":%s}},{"r":""}]', '""'))
inner_of <- list(a = function(v) v[[1]]$b, b = function(v) v$b[[1]], c = function(v) v$r[[1]]$c)
for (shape in names(shapes)) {
  doc <- function(k) nest(k, shapes[[shape]][1], shapes[[shape]][2])
  setTimeLimit(elapsed = 60, transient = TRUE)
  got <- try(lapply(c(1:6, 150), function(k) parse_text(doc(k))), silent = TRUE)
  setTimeLimit(elapsed = Inf)
  check(!inherits(got, "try-error"), paste("records nested in records, shape", shape, "is read in time"))
  if (inherits(got, "try-error")) next
  check(identical(class(got[[1]]), if (shape == "a") "list" else "data.frame"), paste("records nested in records, shape", shape, "has its form"))
  for (k in 2:6) check(identical(inner_of[[shape]](got[[k]]), got[[k - 1]]), paste("records nested in records, shape", shape, "inner result"))
  check(identical(inner_of[[shape]](got[[7]]), parse_text(doc(149))), paste("records nested in records, shape", shape, "inner result at 150 levels"))
  # The two records of the outermost array as two lines.
  last <- sub("^.*,(\\{[^{}]*\\})\\]$", "\\1", doc(1))
  whole <- doc(60)
  lines <- c(substring(whole, 2, nchar(whole) - nchar(last) - 2), last)
  path <- tempfile(fileext = ".ndjson")
  writeLines(lines, path)
  setTimeLimit(elapsed = 60, transient = TRUE)
  nd <- try(list(stream_in(path, verbose = FALSE), stream_in(file(path), verbose = FALSE)), silent = TRUE)
  setTimeLimit(elapsed = Inf)
  check(!inherits(nd, "try-error") && identical(nd[[1]], parse_text(doc(60))) && identical(nd[[2]], nd[[1]]),
        paste("records nested in records, shape", shape, "as NDJSON"))
  unlink(path)
}

# The nesting limit is the same whether the lines become a data frame or a
# list of records.
for (k in 996:1002) {
  path <- tempfile(fileext = ".ndjson")
  writeLines(paste0('{"a":', strrep("[", k), strrep("]", k), "}"), path)
  check(identical(fails(stream_in(path, verbose = FALSE)), fails(stream_in(path, verbose = FALSE, simplifyDataFrame = FALSE))),
        "NDJSON nesting limit depends on the form of the result")
  check(identical(fails(stream_in(path, verbose = FALSE)), fails(parse_text(paste0("[", readLines(path), "]")))),
        "NDJSON nesting limit differs from that of an array of records")
  unlink(path)
}

## ---- properties that hold for every document -------------------------------
rand_string <- function() {
  pool <- c(letters, LETTERS, 0:9, " ", "_", "\\n", "\\t", "\\\"", "\\\\", "\\u00e9", "\\u2603", "é", "☃", "\U0001F600", "\\/")
  paste0('"', paste(sample(pool, sample(c(0:12, 20, 70), 1), TRUE), collapse = ""), '"')
}
rand_number <- function() switch(sample(4, 1), as.character(sample(-1000:1000, 1)), format(rnorm(1) * 10^sample(-5:8, 1), digits = sample(1:17, 1)),
                                 as.character(sample(c(2147483647, 2147483648, -2147483648, 0), 1)), sprintf("%.3f", runif(1, -1e4, 1e4)))
rand_ws <- function() if (runif(1) < 0.15) sample(c(" ", "\n", "\t", "\r\n"), 1) else ""
rand_record <- function(depth, n = sample(1:5, 1)) {
  keys <- if (n > 9) paste0("key", seq_len(n)) else sample(c("id", "name", "x", "y", "flag", "tags", "ké", "a b", ""), n)
  paste0("{", rand_ws(), paste(sprintf('"%s"%s:%s%s', keys, rand_ws(), rand_ws(), vapply(keys, function(k) rand_value(depth + 1), "")), collapse = ","), rand_ws(), "}")
}
rand_value <- function(depth) {
  kind <- sample(if (depth >= 4) 1:5 else 1:9, 1)
  if (kind == 1) return(sample(c("true", "false"), 1))
  if (kind == 2) return("null")
  if (kind <= 4) return(rand_number())
  if (kind == 5) return(rand_string())
  n <- sample(c(0:6, 17, 40), 1, prob = c(1, 3, 3, 3, 2, 2, 2, 0.5, 0.3))
  if (kind > 7) return(rand_record(depth, n))
  g <- sample(1:5, 1)
  gen <- function() switch(g, rand_number(), rand_string(), sample(c("true", "false", "null"), 1), rand_record(depth), rand_value(depth + 1))
  paste0("[", rand_ws(), paste(vapply(seq_len(n), function(i) gen(), ""), collapse = paste0(",", rand_ws())), rand_ws(), "]")
}
docs <- vapply(1:400, function(i) rand_value(0), "")
path <- tempfile(fileext = ".json")
have_jsonlite <- requireNamespace("jsonlite", quietly = TRUE)
for (doc in docs) {
  simplified <- parse_text(doc)
  plain <- parse_text(doc, simplifyVector = FALSE)
  check(validate(doc), "a generated document is reported as invalid")
  check(identical(parse_text(prettify(doc)), simplified) && identical(parse_text(minify(doc)), simplified), "prettify() or minify() changes the content")
  check(identical(as.character(minify(prettify(doc))), as.character(minify(doc))), "minify(prettify(x)) differs from minify(x)")
  writeBin(charToRaw(enc2utf8(doc)), path)
  check(identical(read_json(path, simplifyVector = TRUE), simplified) && identical(read_json(path), plain), "read_json() differs from fromJSON()")
  if (have_jsonlite) check(isTRUE(all.equal(plain, jsonlite::fromJSON(doc, simplifyVector = FALSE))), "unsimplified result differs from jsonlite")
  # One document per line is read like an array of those documents.
  check(identical(stream_in(textConnection(rep(as.character(minify(doc)), 3))), parse_text(paste0("[", doc, ",", doc, ",", doc, "]"))),
        "stream_in() differs from fromJSON() of the same records")
}
# A damaged document is either rejected by everything or accepted by everything.
damage <- function(s) {
  b <- charToRaw(s); i <- sample(length(b), 1)
  out <- switch(sample(3, 1), rawToChar(b[-i]), rawToChar(append(b, charToRaw(sample(c(",", "]", "}", "\"", "\\", "[", "{", "0", "e", "-", ".", ":"), 1)), i)),
                rawToChar(b[seq_len(max(0, length(b) - sample(1:3, 1)))]))
  Encoding(out) <- "UTF-8"
  out
}
for (doc in vapply(sample(docs[nchar(docs, "bytes") > 3], 400, TRUE), damage, "")) {
  ok <- !fails(parse_text(doc, simplifyVector = FALSE))
  check(identical(ok, !fails(parse_text(doc))), "simplification changes whether a document is accepted")
  check(identical(ok, as.logical(validate(doc))), "validate() disagrees with fromJSON() on a damaged document")
  writeBin(charToRaw(enc2utf8(doc)), path)
  check(identical(ok, !fails(read_json(path))), "read_json() disagrees with fromJSON() on a damaged document")
  if (have_jsonlite && ok) check(jsonlite::validate(doc), "accepted a document that jsonlite rejects")
}
unlink(path)

## ---- NDJSON: every line must be one complete document ----------------------
check(fails(stream_in(textConnection(c("[1,2]]", "[3,4]")))), "stream_in() accepts a line with an extra closing bracket")
check(fails(stream_in(textConnection("[1,2],[3,4]"))), "stream_in() accepts two documents on one line")
check(identical(stream_in(textConnection(c("[1,2]", "[3,4]"))), matrix(1:4, 2, byrow = TRUE)), "stream_in() of two arrays")
message_of <- function(expr) tryCatch({ expr; "" }, error = conditionMessage)
check(grepl("record 3", message_of(stream_in(textConnection(c('{"a":1}', '{"a":2}', '{"a":'))))), "error does not name the failing record")

# File-path fast path in stream_in() must agree with connection path (LF, CRLF,
# blank lines, empty files, and error record numbering).
local({
  nd_path <- tempfile(fileext = ".ndjson")
  on.exit(unlink(nd_path), add = TRUE)
  writeBin(charToRaw('{"a":1,"b":"x"}\r\n\r\n   \n{"a":2.5}\r\n{"b":"z","a":3}\n'), nd_path)
  check(identical(stream_in(nd_path), stream_in(file(nd_path))), "stream_in(path) differs from stream_in(file(path)) on CRLF/blank lines")
  check(identical(stream_in(nd_path, simplifyDataFrame = FALSE), stream_in(file(nd_path), simplifyDataFrame = FALSE)), "stream_in(path, simplifyDataFrame=FALSE) differs")
  writeBin(raw(0), nd_path)
  check(identical(stream_in(nd_path), data.frame()), "stream_in(path) on empty file")
  writeBin(charToRaw('{"a":1}\r\n{"a":\r\n'), nd_path)
  check(grepl("record 2", message_of(stream_in(nd_path))), "stream_in(path) error does not name failing record")
})

# What a path could be in 0.1.2, where it was read through an R connection,
# must still work: compressed files, a byte-order mark, and every line end.
local({
  expected <- data.frame(id = 1:3, s = c("r1", "r2", "r3"))
  lines <- c('{"id":1,"s":"r1"}', '{"id":2,"s":"r2"}', '{"id":3,"s":"r3"}')
  dir <- tempfile("glazelite_ndjson_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  for (kind in c("gzfile", "bzfile", "xzfile")) {
    path <- file.path(dir, paste0("data.", kind))
    con <- get(kind)(path, "wb")
    writeLines(lines, con)
    close(con)
    check(identical(stream_in(path), expected), sprintf("stream_in(path) does not read a file written with %s()", kind))
    check(identical(stream_in(path, simplifyVector = FALSE), stream_in(get(kind)(path), simplifyVector = FALSE)),
          sprintf("stream_in(path) and stream_in(%s(path)) differ", kind))
  }
  bom <- as.raw(c(0xef, 0xbb, 0xbf))
  path <- file.path(dir, "plain.ndjson")
  for (eol in c("\n", "\r\n", "\r")) {
    text <- charToRaw(paste0(paste(lines, collapse = eol), eol))
    writeBin(text, path)
    check(identical(stream_in(path), expected), sprintf("stream_in(path) with line end %s", encodeString(eol)))
    writeBin(c(bom, text), path)
    check(identical(stream_in(path), expected), sprintf("stream_in(path) with a byte-order mark and line end %s", encodeString(eol)))
  }
  writeBin(charToRaw("1\n2\r\n3\r4\n\r5\r\r\n6"), path)
  check(identical(stream_in(path), 1:6), "stream_in(path) with mixed line ends")
  # Only the first six bytes are inspected for compression: files shorter
  # than that, and a compressed file with many records, must still be read.
  for (short in c("7", "7\n", "[]", "true", "1\n2\n", '"ab"')) {
    writeBin(charToRaw(short), path)
    check(identical(stream_in(path), stream_in(textConnection(strsplit(short, "\n")[[1]]))),
          sprintf("stream_in(path) on a file of %d bytes", nchar(short)))
  }
  many <- sprintf('{"id":%d,"s":"row %d"}', 1:5000, 1:5000)
  writeLines(many, path)
  zipped <- file.path(dir, "many.ndjson.gz")
  con <- gzfile(zipped, "wb")
  writeLines(many, con)
  close(con)
  check(identical(stream_in(zipped), stream_in(path)) && nrow(stream_in(zipped)) == 5000L,
        "stream_in(path) on a compressed file with 5000 records")
  writeBin(c(bom, charToRaw("\n")), path)
  check(identical(stream_in(path), data.frame()), "stream_in(path) on a file with only a byte-order mark")
  writeBin(charToRaw('{"a":1}\r{"a":\r'), path)
  check(grepl("record 2", message_of(stream_in(path))), "stream_in(path) with CR line ends does not name the failing record")
  missing <- file.path(dir, "no-such-file.ndjson")
  check(grepl("no-such-file.ndjson", message_of(stream_in(missing)), fixed = TRUE), "error for a missing file does not name the file")
})

## ---- streaming and data frame regressions ----------------------------------
local({
  path <- tempfile(fileext = ".ndjson")
  on.exit(unlink(path), add = TRUE)
  writeLines("original", path)
  out <- file(path)
  for (bad in list(0, -1, 0.5, 1.5, Inf, NA, TRUE, "2", c(1, 2), 2^31)) {
    check(fails(stream_out(data.frame(id = 1:2), out, pagesize = bad)),
          "invalid output pagesize accepted")
    check(fails(stream_in(path, handler = identity, pagesize = bad)),
          "invalid input pagesize accepted")
  }
  check(!isOpen(out) && identical(readLines(path), "original"),
        "invalid pagesize touched output")
  close(out)
  stream_out(data.frame(id = 1:2), file(path), pagesize = 1)
  check(identical(stream_in(path), data.frame(id = 1:2)), "single-record pages")

  # A valid prefix must never be delivered as a complete record.
  for (compressed in c(FALSE, TRUE)) {
    write_bytes <- function(bytes) {
      con <- if (compressed) gzfile(path, "wb") else file(path, "wb")
      on.exit(close(con))
      writeBin(bytes, con)
    }
    write_bytes(as.raw(c(49, 0, 50, 10)))
    delivered <- FALSE
    receive <- function(page) { delivered <<- TRUE }
    check(fails(stream_in(path)), "path accepted embedded NUL")
    check(fails(stream_in(file(path))), "connection accepted embedded NUL")
    check(fails(stream_in(path, handler = receive)) && !delivered,
          "handler received a truncated record")
    write_bytes(charToRaw("1\n2"))
    check(identical(stream_in(file(path)), 1:2), "missing final newline rejected")
    got <- integer()
    stream_in(path, handler = function(page) got <<- c(got, page), pagesize = 1L)
    check(identical(got, 1:2), "handler lost final record without newline")
  }

  # Row names and a column that is itself named "_row": as in jsonlite, the
  # row names take the place of the column, in every layout; unlike jsonlite,
  # with a warning. The expected strings are what jsonlite 2.0.0 writes.
  warned <- function(expr) {
    hit <- FALSE
    value <- withCallingHandlers(expr, warning = function(w) {
      if (grepl("'_row'", conditionMessage(w), fixed = TRUE)) hit <<- TRUE
      invokeRestart("muffleWarning")
    })
    structure(as.character(value), warned = hit)
  }
  row_case <- function(x, expected, ..., warn = TRUE) {
    got <- warned(toJSON(x, ...))
    check(identical(as.character(got), expected) && identical(attr(got, "warned"), warn),
          paste0("_row column: expected ", expected, if (warn) " with" else " without", " a warning, got ",
                 as.character(got), if (attr(got, "warned")) " with" else " without", " one"))
  }
  x <- data.frame(id = 7L, row.names = "A")
  names(x) <- "_row"
  row_case(x, '[{"_row":"A"}]')
  row_case(x, '{"_row":["A"]}', dataframe = "columns")
  row_case(x, '[["A"]]', dataframe = "values")
  row_case(x, '[{"_row":7}]', rownames = FALSE, warn = FALSE)
  first <- data.frame(a = 1:2, b = c("u", "v"), row.names = c("A", "B"))
  names(first)[1] <- "_row"
  row_case(first, '[{"_row":"A","b":"u"},{"_row":"B","b":"v"}]')
  row_case(first, '{"_row":["A","B"],"b":["u","v"]}', dataframe = "columns")
  row_case(first, '[["A","u"],["B","v"]]', dataframe = "values")
  row_case(first, '[{"_row":1,"b":"u"},{"_row":2,"b":"v"}]', rownames = FALSE, warn = FALSE)
  last <- data.frame(a = 1:2, b = c("u", "v"), row.names = c("A", "B"))
  names(last)[2] <- "_row"
  row_case(last, '[{"a":1,"_row":"A"},{"a":2,"_row":"B"}]')
  row_case(list(k = last), '{"k":[{"a":1,"_row":"A"},{"a":2,"_row":"B"}]}')
  pretty_rows <- warned(toJSON(last, pretty = TRUE))
  check(identical(as.character(minify(pretty_rows)), '[{"a":1,"_row":"A"},{"a":2,"_row":"B"}]') && attr(pretty_rows, "warned"),
        "pretty output with a _row column")
  # Automatic row names are not written by default, so the column stays.
  automatic <- data.frame(a = 5:6, b = c("u", "v"))
  names(automatic)[1] <- "_row"
  row_case(automatic, '[{"_row":5,"b":"u"},{"_row":6,"b":"v"}]', warn = FALSE)
  row_case(automatic, '[{"_row":1,"b":"u"},{"_row":2,"b":"v"}]', rownames = TRUE)
  # A list column and a data frame column named "_row" are replaced as well.
  nested <- data.frame(a = 5:6, row.names = c("A", "B"))
  nested[["_row"]] <- I(list(1, 2))
  row_case(nested, '[{"a":5,"_row":"A"},{"a":6,"_row":"B"}]')
  nested[["_row"]] <- data.frame(z = 1:2)
  row_case(nested, '[{"a":5,"_row":"A"},{"a":6,"_row":"B"}]')
  out_path <- tempfile(fileext = ".ndjson")
  streamed <- warned({ stream_out(last, out_path); readLines(out_path) })
  check(identical(as.character(streamed), c('{"a":1,"_row":"A"}', '{"a":2,"_row":"B"}')) && attr(streamed, "warned"),
        "stream_out() with a _row column")
  written <- warned({ write_json(last, out_path); readLines(out_path, warn = FALSE) })
  check(identical(as.character(written), '[{"a":1,"_row":"A"},{"a":2,"_row":"B"}]') && attr(written, "warned"),
        "write_json() with a _row column")
  # With warnings turned into errors, nothing is left open or half-written.
  old <- options(warn = 2)
  check(fails(toJSON(last)) && fails(write_json(last, out_path)), "warn = 2 does not turn the _row warning into an error")
  options(old)
  check(identical(json(data.frame(a = 1L)), '[{"a":1}]'), "writer unusable after a _row warning turned into an error")
  unlink(out_path)
  if (requireNamespace("jsonlite", quietly = TRUE)) {
    for (d in list(x, first, last, automatic)) for (layout in c("rows", "columns", "values")) {
      ours <- suppressWarnings(as.character(toJSON(d, dataframe = layout)))
      check(identical(ours, as.character(jsonlite::toJSON(d, dataframe = layout))),
            paste("_row column differs from jsonlite in layout", layout))
    }
  }

  fields <- sprintf('"k%d":"v"', 1:2000)
  doc <- paste0("[{},{", paste(fields, collapse = ","), "}]")
  wide <- fromJSON(doc)
  check(identical(dim(wide), c(2L, 2000L)) && all(is.na(wide[1, ])) &&
        all(wide[2, ] == "v"), "late columns after an empty first record")
  check(identical(fromJSON('[{"x":null},{"x":1},{"x":1.5}]')$x, c(NA, 1, 1.5)),
        "late numeric column promotion")
})

## ---- stream_in() with a handler: pages read from the file in C++ ------------
# A file path with a handler is read page by page in C++. Whatever the page
# size, and wherever the pieces that are read from the file end, the pages
# must hold what stream_in(path) returns for the whole file, and input that
# is an error there must be the same error here.
local({
  dir <- tempfile("glazelite_pages_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  path <- file.path(dir, "pages.ndjson")
  # The pages of `path`, or the error message. `piece` bytes are read from
  # the file at a time.
  pages <- function(pagesize, piece = 1048576L, simplify = FALSE) {
    got <- list()
    tryCatch({
      glazelite:::.stream_pages(path, function(page) got[[length(got) + 1L]] <<- page,
                                as.integer(pagesize), simplify, simplify, simplify, TRUE,
                                piece = as.integer(piece))
      got
    }, error = conditionMessage)
  }
  whole <- function() {
    all <- tryCatch(stream_in(path, simplifyVector = FALSE), error = conditionMessage)
    if (is.data.frame(all)) list() else all
  }
  bom <- as.raw(c(0xef, 0xbb, 0xbf))
  wide <- as.raw(c(0xc3, 0xa9, 0xe6, 0x97, 0xa5, 0xf0, 0x9f, 0x98, 0x80))  # 2, 3 and 4 bytes
  many <- paste0(sprintf('{"id":%d,"s":"%s"}', 1:40, strrep("x", (1:40 * 7L) %% 23L)),
                 c("\n", "\r\n", "\r"), collapse = "")
  inputs <- list(
    "three records" = charToRaw('{"a":1}\n{"a":2}\n{"a":3}\n'),
    "CR line ends" = charToRaw('1\r2\r3\r'),
    "CR LF and blank lines" = charToRaw('1\r\n\r\n2\r\n   \r\n3\r\n4'),
    "mixed line ends" = charToRaw("1\n2\r\n3\r4\n\r5\r\r\n6"),
    "leading blank lines" = charToRaw('\r\n\r\n\r\n[1,2]\r\n'),
    "escaped line ends in strings" = charToRaw('"a\\r\\nb"\r\n"c"\r'),
    "byte-order mark" = c(bom, charToRaw('{"s":"a"}\r\n{"s":"b"}')),
    "byte-order mark and a blank line" = c(bom, charToRaw('\n')),
    "byte-order mark only" = bom,
    "multi-byte characters" = c(charToRaw('{"s":"'), wide, charToRaw('"}\r\n["'), wide, wide, charToRaw('"]\n')),
    "one byte" = charToRaw('7'),
    "empty file" = raw(0),
    "blank lines only" = charToRaw('\n\n \n'),
    "one CR" = charToRaw('\r'),
    "CR, CR LF, CR" = charToRaw('\r\r\n\r'),
    "forty records, every line end" = charToRaw(many),
    "no final line end" = charToRaw('{"a":1}\n{"a":2}'),
    # Errors: the message, with the number of the record in the file.
    "invalid third record" = charToRaw('{"a":1}\n{"a":2}\n{"a":\n{"a":4}\n'),
    "invalid last record" = charToRaw('1\n2\n3\n4\n5\n[\n'),
    "invalid UTF-8" = c(charToRaw('1\n2\n{"s":"a'), as.raw(0xff), charToRaw('"}\n')),
    "Latin-1 text" = c(charToRaw('{"s":"caf'), as.raw(0xe9), charToRaw('"}\n')),
    "byte-order mark on the second line" = c(charToRaw('1\n'), bom, charToRaw('2\n')),
    "embedded NUL" = as.raw(c(49, 10, 50, 0, 51, 10, 52, 10)),
    "Ctrl-Z between lines" = c(charToRaw('1\n'), as.raw(0x1a), charToRaw('\n2\n'))
  )
  for (name in names(inputs)) {
    writeBin(inputs[[name]], path)
    expected <- whole()
    for (pagesize in c(1L, 2L, 3L, 7L, 1000L)) for (piece in c(1048576L, 1L, 2L, 3L, 5L, 64L)) {
      got <- pages(pagesize, piece)
      label <- sprintf("stream_in() pages, %s, pagesize %d, piece %d", name, pagesize, piece)
      # Where a page ends must not depend on where a piece ends.
      if (piece == 1048576L) in_one_piece <- got
      check(identical(got, in_one_piece), paste(label, "(pages differ from those read in one piece)"))
      if (is.character(expected)) {
        check(identical(got, expected), paste(label, "(expected the error of the whole file)"))
      } else {
        check(is.list(got) && identical(unlist(got, recursive = FALSE), if (length(expected)) expected),
              label)
        check(is.list(got) && all(lengths(got) <= pagesize) && all(lengths(got) > 0L),
              paste(label, "(page sizes)"))
      }
    }
  }
  writeBin(inputs[["invalid third record"]], path)
  later <- pages(2L)
  check(is.character(later) && grepl("record 3", later, fixed = TRUE),
        "an error on a later page does not number the record within the file")

  # The public interface, with the piece size that is really used: a file of
  # several pieces, simplified pages, and a page size that divides nothing.
  records <- data.frame(id = 1:30000, x = (1:30000) / 7,
                        s = sprintf("row %d %s", 1:30000, strrep("y", (1:30000) %% 90L)))
  stream_out(records, path)
  check(file.size(path) > 2 * 1048576, "the test file is too small to span several pieces")
  got <- list()
  value <- withVisible(stream_in(path, handler = function(page) got[[length(got) + 1L]] <<- page,
                                 pagesize = 999L))
  check(is.null(value$value) && !value$visible, "stream_in() with a handler does not return NULL invisibly")
  check(all(vapply(got, nrow, 1L) == c(rep(999L, 30L), 30L)), "pages of a large file have the wrong sizes")
  bound <- do.call(rbind, got)
  check(identical(bound$id, records$id) && identical(bound$x, records$x) && identical(bound$s, records$s),
        "pages of a large file do not hold the values that were written")
  check(identical(stream_in(path), records), "stream_in(path) of the large file differs from what was written")

  # The file is released when the handler stops, and a missing file is named.
  failed <- fails(stream_in(path, handler = function(page) stop("handler stops")))
  check(failed && file.remove(path) && !file.exists(path), "the file stays open after an error in the handler")
  message_of <- function(expr) tryCatch({ expr; "" }, error = conditionMessage)
  check(grepl("pages.ndjson", message_of(stream_in(path, handler = identity)), fixed = TRUE),
        "error for a missing file with a handler does not name the file")
  check(grepl("handler", message_of(stream_in(path, handler = 1)), fixed = TRUE), "a handler that is no function is not rejected")

  # A compressed file with a handler goes through an R connection; the text
  # is taken as UTF-8 there as well.
  text <- c(bom, charToRaw('{"s":"'), wide, charToRaw('"}\n{"s":"b"}\n{"s":"c"}\n'))
  zipped <- file.path(dir, "pages.ndjson.gz")
  con <- gzfile(zipped, "wb")
  writeBin(text, con)
  close(con)
  writeBin(text, path)
  plain <- list()
  stream_in(path, handler = function(page) plain[[length(plain) + 1L]] <<- page, pagesize = 2L)
  packed <- list()
  stream_in(zipped, handler = function(page) packed[[length(packed) + 1L]] <<- page, pagesize = 2L)
  check(length(plain) == 2L && identical(plain, packed), "pages of a compressed file differ from those of the plain file")
  check(identical(Encoding(plain[[1L]]$s[1L]), "UTF-8") && identical(charToRaw(plain[[1L]]$s[1L]), wide),
        "multi-byte text in a page is not UTF-8")

  # An error on a later page of a compressed file or of a connection names
  # the record by its number in the input, as for a plain file. Blank lines
  # are no records.
  bad <- charToRaw('1\n2\n\n  \nbad\n4\n')
  con <- gzfile(zipped, "wb")
  writeBin(bad, con)
  close(con)
  writeBin(bad, path)
  for (pagesize in c(1L, 2L, 3L, 1000L)) for (source in c("plain", "compressed", "connection")) {
    input <- switch(source, plain = path, compressed = zipped, connection = file(path))
    msg <- message_of(stream_in(input, handler = function(page) NULL, pagesize = pagesize))
    check(identical(msg, "invalid JSON in record 3"),
          sprintf("record number of an error, %s, pagesize %d", source, pagesize))
  }
  writeBin(text, path)  # what the checks below read

  # `encoding`: a file that is not UTF-8 is converted while it is read.
  for (bad in list(NA_character_, c("UTF-8", "latin1"), 1, "", NULL)) {
    check(fails(stream_in(path, encoding = bad)), "an invalid encoding argument is accepted")
  }
  for (same in c("UTF-8", "utf-8", "UTF8", "UTF-8-BOM")) {
    check(identical(stream_in(path, encoding = same), stream_in(path)), paste("encoding", same, "is not read as UTF-8"))
  }
  check(fails(stream_in(file(path), encoding = "latin1")), "encoding is accepted together with a connection")
  check(identical(stream_in(file(path), encoding = "UTF-8"), stream_in(path)), "encoding UTF-8 is rejected for a connection")
  check(grepl("no-such-encoding", message_of(stream_in(path, encoding = "no-such-encoding")), fixed = TRUE),
        "error for an unknown encoding does not name it")
  check(grepl("missing.ndjson", message_of(stream_in(file.path(dir, "missing.ndjson"), encoding = "latin1")), fixed = TRUE),
        "error for a missing file with an encoding does not name the file")
  # The converted text passes through the native encoding, so the rest needs
  # a session that can represent it.
  if (isTRUE(l10n_info()[["UTF-8"]])) {
    expected <- data.frame(s = c("café", "x", "y"))
    writeBin(c(charToRaw('{"s":"caf'), as.raw(0xe9), charToRaw('"}\n{"s":"x"}\n{"s":"y"}\n')), path)
    check(fails(stream_in(path)), "Latin-1 text is accepted as UTF-8")
    check(identical(stream_in(path, encoding = "latin1"), expected), "encoding = \"latin1\" without a handler")
    got <- list()
    stream_in(path, handler = function(page) got[[length(got) + 1L]] <<- page, pagesize = 2L, encoding = "latin1")
    check(length(got) == 2L && identical(do.call(rbind, got), expected), "encoding = \"latin1\" with a handler")
    check(identical(stream_in(file(path, encoding = "latin1")), expected), "a connection that declares Latin-1")
    # What 0.2.0 did for a path, conversion from UTF-8 by R, is still there
    # for a connection that asks for it.
    writeBin(text, path)
    converted <- list()
    stream_in(file(path, encoding = "UTF-8"), handler = function(page) converted[[length(converted) + 1L]] <<- page, pagesize = 2L)
    check(identical(converted, plain), "a connection that declares UTF-8 gives different pages")
  }
})

## ---- deep nesting ----------------------------------------------------------
for (depth in c(50, 250, 300, 900)) {
  deep <- paste0(strrep("[", depth), strrep("]", depth))
  if (!fails(parse_text(deep))) {
    pretty <- try(as.character(prettify(deep)), silent = TRUE)
    check(inherits(pretty, "try-error") || identical(as.character(minify(pretty)), deep),
          sprintf("prettify() returns something other than the document at depth %d", depth))
  }
}
check(fails(parse_text(paste0(strrep("[", 5000), strrep("]", 5000)))), "5000 levels of nesting are accepted")
# Exact depth limit (1000): simplified, unsimplified, and validate() must agree.
for (inner in c("1", '[{"a":1}]', "[[1]]", "[]", "{}")) {
  for (d in c(998L, 999L, 1000L, 1001L)) {
    doc <- paste0(strrep("[", d), inner, strrep("]", d))
    ok_s <- !fails(parse_text(doc, simplifyVector = TRUE))
    ok_u <- !fails(parse_text(doc, simplifyVector = FALSE))
    ok_v <- isTRUE(as.logical(validate(doc)))
    check(identical(ok_s, ok_u) && identical(ok_s, ok_v),
          sprintf("depth %d (%s): simplifyVector=TRUE/FALSE and validate() disagree", d, inner))
  }
}

## ---- bytes-encoded strings must fail via C++ exceptions (no resource leak) --
bytes_dir <- tempfile("glazelite_bytes_")
dir.create(bytes_dir)
bytes_str <- "caf\xe9"
Encoding(bytes_str) <- "bytes"
check(fails(toJSON(bytes_str)), "toJSON() accepted bytes-encoded string")
check(fails(write_json(bytes_str, file.path(bytes_dir, "out.json"))), "write_json() accepted bytes-encoded string")
check(length(list.files(bytes_dir, all.files = TRUE, no.. = TRUE)) == 0L,
      "write_json() left a temporary file after bytes-encoding error")
unlink(bytes_dir, recursive = TRUE)
bytes_json <- paste0('"', bytes_str, '"')
Encoding(bytes_json) <- "bytes"
check(fails(fromJSON(bytes_json)), "fromJSON() accepted bytes-encoded string")
check(fails(validate(bytes_json)), "validate() accepted bytes-encoded string")

## ---- writer: fast and general code paths must agree ------------------------
level_na <- addNA(factor(c("a", NA)))
check(identical(json(level_na), '["a",null]'), "a factor level that is NA is not written as null")
# In a record it is left out, as a missing value is and as jsonlite does.
check(identical(json(data.frame(f = level_na)), '[{"f":"a"},{}]'), "NA factor level in a data frame")
vec <- function(type, n) switch(type,
  int = sample(c(NA, 0L, .Machine$integer.max, sample(-1000:1000, 20)), n, TRUE), dbl = sample(c(NA, NaN, Inf, -Inf, sample(doubles, 30)), n, TRUE),
  lgl = sample(c(TRUE, FALSE, NA), n, TRUE), chr = sample(c(NA, "", "a b", "q\"q", "t\tn\n", "é☃", "c\x01d", strrep("L", 70)), n, TRUE),
  fct = factor(sample(c("a", "b \"q\"", NA), n, TRUE), levels = c("z", "a", "b \"q\"")), date = as.Date(sample(c(NA, -1, 0, 19000:20500), n, TRUE), origin = "1970-01-01"))
types <- c("int", "dbl", "lgl", "chr", "fct", "date")
rand_df <- function(n) {
  d <- as.data.frame(setNames(lapply(sample(types, 4, TRUE), vec, n), paste0("c", 1:4)), stringsAsFactors = FALSE)
  if (n > 0 && runif(1) < 0.4) d$m <- matrix(sample(doubles, n * 2), n)
  if (n > 0 && runif(1) < 0.4) d$l <- lapply(seq_len(n), function(i) if (i %% 3 == 0) NULL else vec(sample(types[1:4], 1), sample(0:3, 1)))
  if (n > 0 && runif(1) < 0.3) rownames(d) <- paste0("row", seq_len(n))
  d
}
objects <- c(lapply(1:150, function(i) rand_df(sample(c(0, 1, 2, 7, 60), 1))), lapply(1:150, function(i) vec(sample(types, 1), sample(c(0, 1, 2, 30), 1))),
             lapply(1:60, function(i) lapply(seq_len(sample(0:4, 1)), function(j) vec(sample(types, 1), sample(0:3, 1)))),
             lapply(1:40, function(i) array(vec(sample(types[1:5], 1), 24), sample(list(c(2L, 3L, 4L), c(4L, 6L), c(1L, 24L), 24L), 1)[[1]])))
out <- tempfile(fileext = ".json")
for (x in objects) {
  for (opts in list(list(), list(dataframe = "columns"), list(dataframe = "values", na = "string"), list(auto_unbox = TRUE, digits = 4), list(factor = "integer", Date = "epoch"))) {
    compact <- do.call(json, c(list(x), opts))
    pretty <- do.call(json, c(list(x), opts, list(pretty = TRUE)))
    check(validate(compact), "toJSON() writes invalid JSON")
    check(identical(as.character(minify(pretty)), compact), "pretty and compact output differ in content")
    do.call(write_json, c(list(x, out), opts))
    check(identical(readChar(out, file.info(out)$size, useBytes = TRUE), enc2utf8(compact)) ||
            identical(readBin(out, "raw", file.info(out)$size), charToRaw(enc2utf8(compact))), "write_json() and toJSON() differ")
    if (have_jsonlite && is.data.frame(x) && is.null(x$l)) {
      theirs <- as.character(do.call(jsonlite::toJSON, c(list(x, digits = 4, na = "string"), opts[setdiff(names(opts), c("digits", "na"))])))
      ours <- do.call(json, c(list(x, digits = 4, na = "string"), opts[setdiff(names(opts), c("digits", "na"))]))
      check(identical(ours, theirs), "data frame output differs from jsonlite")
    }
  }
}
frames <- objects[1:150]
for (d in frames[vapply(frames, function(x) nrow(x) > 0, TRUE)]) {
  stream_out(d, out)
  via_con <- tempfile(); stream_out(d, file(via_con), pagesize = 7)
  check(identical(readLines(out), readLines(via_con)), "stream_out() to a path and to a connection differ")
  check(length(readLines(out)) == nrow(d), "stream_out() does not write one line per row")
  unlink(via_con)
}
unlink(out)

## ---- numbers must not depend on the locale ---------------------------------
# R starts with the "C" locale for numbers, but Sys.setlocale() and libraries
# loaded into the session can change it. Under a locale with a decimal comma,
# a rounded number was written as "1,23e-07", which is two numbers in JSON,
# and the fraction of a second in a TOML time was dropped. The check runs
# where such a locale exists.
local({
  x <- c(1.23e-7, pi * 1e10, 1.5, 2^31 + 0.5, 1e300, -1.234e-6)
  values <- function() list(
    json(x, digits = 3), json(x, digits = I(3)), json(x, digits = 12), json(x, digits = NA),
    json(x, digits = 3, always_decimal = TRUE), json(data.frame(a = x), digits = I(4)),
    as.character(toTOML(list(x = x), digits = 3)), as.character(toTOML(list(x = x))),
    as.character(toYAML(list(x = x), digits = I(3))), as.character(toYAML(list(x = x))),
    as.numeric(fromTOML("d = 2024-01-02T03:04:05.25Z")$d),
    fromJSON("[1.5,2.25e3,1e-7]"), fromTOML("x = [1.5, 2.25e3, 1e-7]")$x, fromYAML("x: [1.5, 2.25e3, 1.0e-7]")$x)
  expected <- values()
  check(identical(expected[[2]], "[1.23e-07,3.14e+10,1.5,2.15e+09,1e+300,-1.23e-06]"), "significant digits")
  check(identical(expected[[11]], 1704164645.25), "fraction of a second in a TOML time")
  old <- Sys.getlocale("LC_NUMERIC")
  for (locale in c("de_DE.UTF-8", "German_Germany.utf8", "de_DE", "German", "fr_FR.UTF-8")) {
    if (!nzchar(suppressWarnings(Sys.setlocale("LC_NUMERIC", locale)))) next
    comma <- identical(Sys.localeconv()[["decimal_point"]], ",")
    got <- tryCatch(values(), error = function(e) conditionMessage(e))
    suppressWarnings(Sys.setlocale("LC_NUMERIC", old))
    if (comma) {
      check(identical(got, expected), "numbers are written or read differently under a locale with a decimal comma")
      break
    }
  }
})

## ---- optional: the reader under gctorture ----------------------------------
# Slow, so it only runs when GLAZELITE_TEST_GCTORTURE is set. Parsing with a
# garbage collection at every allocation exposes R objects that are not
# protected. The torture run comes first, so that no earlier result keeps the
# strings alive.
if (nzchar(Sys.getenv("GLAZELITE_TEST_GCTORTURE"))) {
  torture <- function(text) {
    invisible(gctorture2(step = 1L))
    got <- try(parse_text(text), silent = TRUE)
    invisible(gctorture2(step = 0L))
    junk <- lapply(1:3000, function(i) paste0(strrep(sample(letters, 1), sample(1:120, 1)), i))
    identical(got, parse_text(text))
  }
  # These strings must not occur anywhere else in this file: a live copy
  # elsewhere would keep them from being collected.
  long <- function(i) paste0(strrep("G", 70), i)
  check(torture(paste0("{", paste(sprintf('"%s": {"a%d": [1, "x%d", {"b%d": "%s"}]}', vapply(1:6, long, ""), 1:6, 1:6, 1:6, strrep("H", 80)), collapse = ","), "}")),
        "gctorture: object with long keys")
  check(torture(paste0("[", paste(sprintf('{"id": %d, "name": "n%d", "long": "%s%d"}', 1:40, 1:40, strrep("J", 70), 1:40), collapse = ","), "]")),
        "gctorture: data frame with long strings")
  check(torture(paste0("[", paste(sprintf('["%s%d", "b%d"]', strrep("P", 70), 1:40, 1:40), collapse = ","), "]")), "gctorture: matrix of long strings")
  check(torture(paste0('{"a": [', paste(sprintf('"%s%d"', strrep("R", 70), 1:40), collapse = ","), "]}")), "gctorture: array of long strings")
  check(torture(paste0("[", paste(sprintf('{"gu%d": [%d, "gs%d"], "gw%d": {"gz%d": null}}', 1:40, 1:40, 1:40, 1:40, 1:40), collapse = ","), "]")),
        "gctorture: records with unique keys")
  # Columns of every kind, with strings too long for the string cache: a list
  # column that starts as strings, one that starts as objects and is read a
  # second time, a nested data frame, and empty arrays that get their type.
  i <- 1:40
  check(torture(paste0("[", paste(sprintf('{"s": %s, "p": %s, "q": {"v": "%s%d", "w": ["%s%d"]}, "e": %s}',
                                          ifelse(i < 30, sprintf('"%s%d"', strrep("Q", 70), i), sprintf('["%s%d"]', strrep("Q", 71), i)),
                                          ifelse(i < 35, sprintf('{"x": "%s%d"}', strrep("T", 70), i), sprintf('"%s%d"', strrep("T", 71), i)),
                                          strrep("V", 70), i, strrep("W", 70), i,
                                          ifelse(i %% 2 == 0, "[]", sprintf('["%s%d"]', strrep("X", 70), i))), collapse = ","), "]")),
        "gctorture: records with list columns and nested data frames")
  # Pages that stream_in() reads from a file for a handler.
  local({
    path <- tempfile(fileext = ".ndjson")
    on.exit(unlink(path), add = TRUE)
    writeLines(sprintf('{"%s":"%s","n":[%d,{"k":"%s"}],"d":{"e":%d.5}}', strrep("P", 70), paste0(strrep("Q", 75), 1:9),
                       1:9, paste0(strrep("R", 72), 1:9), 1:9), path)
    collect <- function(...) {
      got <- list()
      stream_in(path, handler = function(page) got[[length(got) + 1L]] <<- page, pagesize = 2L, ...)
      got
    }
    for (simplify in c(TRUE, FALSE)) {
      invisible(gctorture2(step = 1L))
      got <- try(collect(simplifyVector = simplify), silent = TRUE)
      invisible(gctorture2(step = 0L))
      junk <- lapply(1:3000, function(i) paste0(strrep(sample(letters, 1), sample(1:120, 1)), i))
      check(length(got) == 5L && identical(got, collect(simplifyVector = simplify)),
            paste("gctorture: pages read from a file, simplifyVector =", simplify))
    }
  })
  # Results that are kept because an enclosing array is read a second time.
  for (shape in names(shapes)) {
    level <- sub('"a"', sprintf('"%s"', strrep(toupper(shape), 70)), shapes[[shape]][1], fixed = TRUE)
    check(torture(nest(7, level, shapes[[shape]][2])), paste("gctorture: records nested in records, shape", shape))
  }
}

if (length(problems)) {
  counts <- table(problems)
  stop(length(counts), " kind(s) of problem:\n  ", paste(sprintf("%s (%d)", names(counts), as.integer(counts)), collapse = "\n  "), call. = FALSE)
}
