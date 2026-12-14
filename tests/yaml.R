# fromYAML() and readYAML(). The public YAML test suite is run by hand with
# tools/yaml-test.R; this script checks what that suite cannot: the R objects
# that come out, the warnings and the errors.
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
# The warnings that evaluating `expr` gives.
warnings_of <- function(expr) {
  out <- character()
  withCallingHandlers(expr, warning = function(w) {
    out <<- c(out, conditionMessage(w))
    invokeRestart("muffleWarning")
  })
  out
}
# The value with any warning dropped.
quiet <- function(expr) suppressWarnings(expr)

## ---- a document gives what fromJSON() gives for the same data ---------------
same <- list(
  scalars = c("i: 1\nf: 1.5\nwhole: 1.0\ns: x\nt: true\nn: null\nq: '1'\n",
              '{"i":1,"f":1.5,"whole":1.0,"s":"x","t":true,"n":null,"q":"1"}'),
  sequences = c("i: [1, 2]\nf: [1.5, 2.0]\nm: [1, 2.5]\ns: [a, b]\nmix: [1, a]\nnone: []\nna: [1, null]\n",
                '{"i":[1,2],"f":[1.5,2.0],"m":[1,2.5],"s":["a","b"],"mix":[1,"a"],"none":[],"na":[1,null]}'),
  block_sequences = c("a:\n  - 1\n  - 2\nb:\n- x\n- y\nc:\n  - - 1\n    - 2\n  - - 3\n    - 4\n",
                      '{"a":[1,2],"b":["x","y"],"c":[[1,2],[3,4]]}'),
  matrix = c("m: [[1, 2], [3, 4]]\nragged: [[1], [2, 3]]\n", '{"m":[[1,2],[3,4]],"ragged":[[1],[2,3]]}'),
  mappings = c("top: 1\na:\n  x: 1\n  b:\n    y: z\nc: {}\nd: {q: {r: {s: true}}}\n",
               '{"top":1,"a":{"x":1,"b":{"y":"z"}},"c":{},"d":{"q":{"r":{"s":true}}}}'),
  records = c("r:\n  - id: 1\n    name: a\n  - id: 2\n    name: b\n    extra: 0.5\n  - id: 3\n",
              '{"r":[{"id":1,"name":"a"},{"id":2,"name":"b","extra":0.5},{"id":3}]}'),
  nested_records = c("- id: 1\n  pos: {x: 1.5, y: 2.5}\n- id: 2\n  pos: {x: 3.5, y: 4.5}\n",
                     '[{"id":1,"pos":{"x":1.5,"y":2.5}},{"id":2,"pos":{"x":3.5,"y":4.5}}]'),
  strings = c("a: \"tab\\there\"\nb: 'C:\\path'\nc: |\n  first\n  second\nd: \"\\u00e9\\U0001F600\"\n\"key with space\": 1\n\"\": 2\n",
              '{"a":"tab\\there","b":"C:\\\\path","c":"first\\nsecond\\n","d":"\\u00e9\\ud83d\\ude00","key with space":1,"":2}'),
  big = c("a: 9223372036854775807\nb: 2147483648\nc: 2147483647\nd: -2147483648\ne: -2147483647\n",
          '{"a":9223372036854775807,"b":2147483648,"c":2147483647,"d":-2147483648,"e":-2147483647}'),
  root_sequence = c("- 1\n- 2\n- 3\n", "[1,2,3]"),
  root_scalar = c("hello\n", '"hello"'),
  root_number = c("42\n", "42"),
  empty = c("", "null"),
  json_is_yaml = c('{"a": [1, 2, {"b": null}], "c": "d", "e": 1.5e3, "f": true}',
                   '{"a": [1, 2, {"b": null}], "c": "d", "e": 1.5e3, "f": true}')
)
for (name in names(same)) {
  yaml <- same[[name]][1]
  json <- same[[name]][2]
  check(identical(fromYAML(yaml), fromJSON(json)), paste("same as JSON:", name))
  check(identical(fromYAML(yaml, simplifyVector = FALSE), fromJSON(json, simplifyVector = FALSE)),
        paste("same as JSON without simplification:", name))
}
records <- "- {a: 1, b: x}\n- {a: 2, p: {x: 1}}\n"
records_json <- '[{"a":1,"b":"x"},{"a":2,"p":{"x":1}}]'
check(is.data.frame(fromYAML(records)), "a sequence of mappings is a data frame")
for (args in list(list(simplifyDataFrame = FALSE), list(simplifyMatrix = FALSE),
                  list(nestedDataFrame = FALSE), list(simplifyVector = FALSE, simplifyDataFrame = TRUE))) {
  check(identical(do.call(fromYAML, c(list(records), args)), do.call(fromJSON, c(list(records_json), args))),
        paste("arguments are passed on:", paste(names(args), collapse = ", ")))
  check(identical(do.call(fromYAML, c(list("[[1, 2], [3, 4]]"), args)), do.call(fromJSON, c(list("[[1,2],[3,4]]"), args))),
        paste("arguments are passed on for a matrix:", paste(names(args), collapse = ", ")))
}

## ---- plain values follow YAML 1.2 --------------------------------------------
value <- function(v) fromYAML(paste0("v: ", v, "\n"))$v
for (v in c("true", "True", "TRUE")) check(identical(value(v), TRUE), paste(v, "is TRUE"))
for (v in c("false", "False", "FALSE")) check(identical(value(v), FALSE), paste(v, "is FALSE"))
for (v in c("yes", "Yes", "no", "No", "on", "off", "y", "n", "tRue", "nUll", "inf", "nan", "NaN")) {
  check(identical(value(v), v), paste(v, "is a string"))
}
for (v in c("null", "Null", "NULL", "~", "")) {
  check(identical(fromYAML(paste0("v: ", v, "\n")), list(v = NULL)), paste0("'", v, "' is null"))
}
numbers <- list("1" = 1L, "-1" = -1L, "+1" = 1L, "0" = 0L, "007" = 7L, "0x1F" = 31L, "0o17" = 15L,
                "1.5" = 1.5, "1.0" = 1, ".5" = 0.5, "1e3" = 1000, "1E3" = 1000, "-1.5e-3" = -0.0015,
                ".inf" = Inf, "-.inf" = -Inf, ".Inf" = Inf, ".INF" = Inf, ".nan" = NaN, ".NaN" = NaN,
                "2147483647" = 2147483647L, "2147483648" = 2147483648, "-2147483648" = -2147483648)
for (v in names(numbers)) check(identical(value(v), numbers[[v]]), paste(v, "is a number of the right type"))
for (v in c("2026-12-14", "2026-12-14T10:00:00Z", "12:30", "1:2:3", "1.2.3", "v1")) {
  check(identical(value(v), v), paste(v, "is a string"))
}
check(identical(value("'1'"), "1") && identical(value('"true"'), "true") && identical(value("'it''s'"), "it's"),
      "quoted values are strings")
check(identical(value("1 # comment"), 1L) && identical(value("true # comment"), TRUE), "a comment ends a value")

# A plain value that starts like a number, a boolean or null and goes on is a
# string. The bundled Glaze reads these with a change that upstream has not
# merged (see inst/COPYRIGHTS); this guards it.
for (v in c("30 days", "6 Mar 2018", "1,000", "12,345.67", "1 2 3", "-2.0 / sqrt(x)", "+4 y", "1.5 kg",
            "1e3 x", ".5 x", "0x1F,2", "true x", "true,false", "null x", "~x", "4#x", "3 - 2", "100%", "4x")) {
  check(identical(value(v), v), paste0("'", v, "' is a string"))
}
check(identical(fromYAML("- 3 apples\n- 1,000\n- -5 degrees\n"), c("3 apples", "1,000", "-5 degrees")),
      "number-like strings in a sequence")
check(identical(fromYAML("[1, 2 3, 4]"), list(1L, "2 3", 4L)) &&
        identical(fromYAML("{a: 1, b: 2 x}"), list(a = 1L, b = "2 x")) &&
        identical(fromYAML("a: [4,5]\nb: [true,false]\n"), list(a = 4:5, b = c(TRUE, FALSE))),
      "number-like strings and numbers in flow collections")
check(identical(fromYAML("3 apples\n"), "3 apples") && identical(fromYAML("a: 3 apples\n  and more\n"), list(a = "3 apples and more")),
      "a number-like string as the document and over two lines")
check(identical(value("1.5 kg # weight"), "1.5 kg"), "a comment after a number-like string")

## ---- strings -------------------------------------------------------------------
check(identical(fromYAML("s: |\n  line one\n  line two\nf: >\n  folded\n  text\n\n  para\nk: |-\n  strip\nq: |+\n  keep\n\n"),
                list(s = "line one\nline two\n", f = "folded text\npara\n", k = "strip", q = "keep\n\n")),
      "block scalars")
check(identical(fromYAML("p: one\n  two\n  three\n"), list(p = "one two three")), "a plain value over several lines")
check(identical(value('"a\\tb\\u00e9\\x41\\n"'), "a\tb\u00e9A\n"), "escapes in a double-quoted string")
check(identical(Encoding(fromYAML("a: \u00e9\n")$a), "UTF-8"), "strings are marked as UTF-8")
latin <- "a: \xe9\n"
Encoding(latin) <- "latin1"
check(identical(fromYAML(latin), list(a = "\u00e9")), "text in another encoding is converted")
check(identical(fromYAML("a: 1 \r\nb: [1,\r\n  2]\r\n"), list(a = 1L, b = 1:2)), "lines that end with CR LF")
check(identical(fromYAML("\ufeffa: 1\n"), list(a = 1L)), "a byte order mark is skipped")
check(identical(fromYAML(c("a: 1", "b:", "  - x", "  - y")), list(a = 1L, b = c("x", "y"))),
      "a character vector is one line for each element")

## ---- anchors, merge keys, keys that are no strings, tags ---------------------
check(identical(fromYAML("a: &x 1\nb: *x\nc: &l [1, 2]\nd: *l\ne: &m {k: v}\nf: *m\n"),
                list(a = 1L, b = 1L, c = 1:2, d = 1:2, e = list(k = "v"), f = list(k = "v"))),
      "anchors and aliases are resolved")
check(grepl("^invalid YAML at line 1", message_of(fromYAML("a: *nope\n"))), "an alias without an anchor is an error")
check(identical(fromYAML("base: &b {x: 1}\nm:\n  <<: *b\n  y: 2\n"),
                list(base = list(x = 1L), m = list("<<" = list(x = 1L), y = 2L))),
      "a merge key is an ordinary key")
check(identical(names(fromYAML("1: a\ntrue: b\n1.5: c\n\"quoted key\": d\n")), c("1", "true", "1.5", "quoted key")),
      "a key that is no string is read as its text")
check(identical(fromYAML("a: !!str 12\nb: !!str true\n"), list(a = "12", b = "true")), "!!str makes a string")
check(identical(fromYAML("a: !mytype {x: 1}\nb: !mytype [1, 2]\nc: !mytype 1\n"),
                list(a = list(x = 1L), b = 1:2, c = "1")),
      "a tag of an application is ignored")
check(identical(fromYAML("a: !!binary aGVsbG8=\n"), list(a = "aGVsbG8=")), "!!binary stays text")

## ---- one document ---------------------------------------------------------------
for (y in c("", "\n\n", "# only a comment\n", "---\n", "...\n", "~\n", "--- # nothing\n...\n")) {
  check(is.null(fromYAML(y)), paste("an empty document is NULL:", encodeString(y)))
}
for (y in c("---\na: 1\n", "---\na: 1\n...\n", "%YAML 1.2\n---\na: 1\n", "# c\n\n---\na: 1\n... # end\n# more\n", "--- {a: 1}\n")) {
  check(identical(fromYAML(y), list(a = 1L)), paste("one document with markers:", encodeString(y)))
}
check(identical(fromYAML("--- |\n  text\n"), "text\n") && identical(fromYAML("--- a\n"), "a"),
      "a value on the line of the document marker")
check(identical(fromYAML("a: ---\nb: ...\n---c: 1\n"), list(a = "---", b = "...", "---c" = 1L)),
      "dashes and dots that are no document markers")
several <- list("a: 1\n---\nb: 2\n" = c(2, 2), "---\na: 1\n---\nb: 2\n---\nc: 3\n" = c(3, 3), "a: 1\n...\nb: 2\n" = c(2, 3),
                "---\n---\n" = c(2, 2), "a: 1\n...\n%YAML 1.2\n---\nb: 2\n" = c(2, 4), "a: 1\r\n--- \r\nb: 2\r\n" = c(2, 2),
                "a: |\n  text\n---\nb: 2\n" = c(2, 3), "--- a\n--- b\n" = c(2, 2))
for (y in names(several)) {
  check(identical(message_of(fromYAML(y)),
                  sprintf("the YAML text holds %d documents, and one is read; the second begins at line %d",
                          several[[y]][1], several[[y]][2])),
        paste("several documents are an error:", encodeString(y)))
}

## ---- a key that is given more than once ----------------------------------------
check(!length(warnings_of(fromYAML("a: 1\nb: {a: 1}\nc: [{a: 1}, {a: 2}]\n"))), "no warning without a repeated key")
check(identical(quiet(fromYAML("a: 1\nb: x\na: 2\n")), list(a = 2L, b = "x")) &&
        identical(quiet(fromYAML("a: 1\nb: x\na: 2\n")), fromJSON('{"a":1,"b":"x","a":2}')),
      "the last value of a repeated key is kept, as in fromJSON()")
check(identical(warnings_of(fromYAML("a: 1\nb: x\na: 2\n")),
                "the YAML document gives a key more than once: 'a'. The last value is kept."),
      "the warning for one repeated key")
check(identical(warnings_of(fromYAML("x: 1\nt:\n  k: 1\n  k: 2\n  k: 3\nu: [{id: 1, id: 2}]\nv: {q: 1, q: 2}\n")),
                "the YAML document gives 3 keys more than once, the first is 't.k'. The last value of each is kept."),
      "one warning for several repeated keys")
check(identical(warnings_of(fromYAML("rows:\n  - {id: 1}\n  - {id: 2, x: a, id: 3}\n")),
                "the YAML document gives a key more than once: 'rows[2].id'. The last value is kept."),
      "the warning names the place in a sequence")
check(identical(quiet(fromYAML("- {id: 1, x: a, id: 2}\n- {id: 3, x: b}\n")),
                data.frame(id = 2:3, x = c("a", "b"))),
      "a repeated key in a row of a data frame")
many <- paste0(c(sprintf("k%d: %d", 1:40, 1:40), "k7: 0", "k3: -1"), collapse = "\n")
check(identical(warnings_of(r <- fromYAML(many)),
                "the YAML document gives 2 keys more than once, the first is 'k7'. The last value of each is kept.") &&
        identical(r$k7, 0L) && identical(r$k3, -1L) && length(r) == 40L,
      "repeated keys in a mapping with many keys")
long_key <- strrep("\u00e9", 300)
w <- warnings_of(fromYAML(paste0(long_key, ": 1\n", long_key, ": 2\n")))
check(length(w) == 1L && nchar(w) < 300L && grepl("...'. The last value is kept.", w, fixed = TRUE) && validUTF8(w),
      "a long repeated key is cut in the warning")
old <- options(warn = 2)
check(grepl("more than once", message_of(fromYAML("a: 1\na: 2\n"))), "the warning as an error under options(warn = 2)")
options(old)
check(identical(fromYAML("a: 1\nb: 2\n"), list(a = 1L, b = 2L)) && !length(warnings_of(fromYAML("a: 1\n"))),
      "the call after a warning has none")

## ---- errors ---------------------------------------------------------------------
check(identical(message_of(fromYAML("a: 1\nb: [1, 2\n")), "invalid YAML at line 3: unexpected end"),
      "a sequence that is not closed")
check(grepl("^invalid YAML at line 2: ", message_of(fromYAML("a: 1\n b: 2\n"))), "wrong indentation names its line")
check(grepl("^invalid YAML at line 4: ", message_of(fromYAML("a: 1\nb: 2\nc:\n\t- 1\n"))), "a tab as indentation names its line")
check(grepl("^invalid YAML at line 1: ", message_of(fromYAML("a: b: c\n"))), "two mapping values on one line")
check(grepl("^invalid YAML at line 2: ", message_of(fromYAML("- 1\nb: 2\n"))), "a mapping inside a sequence at the same level")
bad <- "a: 1\nb: \xff\n"
Encoding(bad) <- "UTF-8"
check(identical(message_of(fromYAML(bad)), "invalid YAML at line 2: the text is not valid UTF-8"), "text that is not UTF-8")
Encoding(bad) <- "bytes"
check(identical(message_of(fromYAML(bad)), "txt is marked as bytes; YAML text must be UTF-8"), "text marked as bytes")
check(identical(message_of(fromYAML('a: "x\\0y"\n')),
                "the YAML document has a string or a key with the character U+0000, which R strings cannot hold"),
      "a string with U+0000")
nested <- function(n) paste0(strrep("[", n), strrep("]", n))
check(identical(lengths(list(fromYAML(nested(64)))), 1L), "64 levels are read")
check(identical(message_of(fromYAML(nested(65))),
                "invalid YAML at line 1: sequences and mappings are nested more than 64 levels deep"),
      "65 levels are an error")
check(grepl("^invalid YAML", message_of(fromYAML(nested(100000)))), "very deep nesting is an error, not a crash")
bomb <- paste0(c("a0: &a0 [x, x, x, x, x, x, x, x, x]",
                 sprintf("a%d: &a%d [*a%d, *a%d, *a%d, *a%d, *a%d, *a%d, *a%d, *a%d, *a%d]", 1:30, 1:30, 0:29, 0:29, 0:29,
                         0:29, 0:29, 0:29, 0:29, 0:29, 0:29)), collapse = "\n")
check(grepl("^invalid YAML", message_of(fromYAML(bomb))), "aliases that would expand without end are an error")
argument <- "txt must be YAML text: one string, or a character vector with one element for each line"
for (x in list(1, NULL, character(), NA_character_, c("a: 1", NA), list("a: 1"))) {
  check(identical(message_of(fromYAML(x)), argument), "txt that is no text is an error")
}
for (name in c("simplifyVector", "simplifyDataFrame", "simplifyMatrix", "nestedDataFrame")) {
  for (bad_flag in list(NA, "yes", c(TRUE, FALSE), NULL)) {
    check(identical(message_of(do.call(fromYAML, c(list("a: 1"), setNames(list(bad_flag), name)))),
                    paste(name, "must be TRUE or FALSE")),
          paste(name, "that is no flag is an error"))
  }
}

## ---- files ----------------------------------------------------------------------
path <- tempfile(fileext = ".yaml")
writeBin(charToRaw("\xef\xbb\xbfname: \xc3\xa9\r\nlist: [1, 2]\r\nrows:\r\n  - {a: 1}\r\n  - {a: 2}\r\n"), path)
check(identical(readYAML(path), list(name = "\u00e9", list = 1:2, rows = data.frame(a = 1:2))),
      "readYAML() reads a file with a byte order mark and CR LF")
check(identical(readYAML(path, simplifyVector = FALSE),
                list(name = "\u00e9", list = list(1L, 2L), rows = list(list(a = 1L), list(a = 2L)))),
      "readYAML() passes its arguments on")
writeBin(charToRaw("a: 1\n---\nb: 2\n"), path)
check(grepl("holds 2 documents", message_of(readYAML(path))), "readYAML() refuses several documents")
writeBin(charToRaw("a: 1\na: 2\n"), path)
check(length(warnings_of(readYAML(path))) == 1L, "readYAML() warns about a repeated key")
writeBin(as.raw(c(0xff, 0xfe, 0x61, 0x00, 0x3a, 0x00)), path)
check(identical(message_of(readYAML(path)), "invalid YAML at line 1: the text is not valid UTF-8"),
      "a file in UTF-16 is an error")
invisible(file.create(path))
check(is.null(readYAML(path)), "an empty file is NULL")
unlink(path)
check(grepl("^cannot open file", message_of(readYAML(path))), "a file that does not exist")
check(grepl("^cannot open file", message_of(readYAML(tempdir()))), "a directory is not read")
check(nzchar(message_of(readYAML(c("a", "b")))) && nzchar(message_of(readYAML(NA_character_))) &&
        nzchar(message_of(readYAML(1))), "a path that is no string")

## ---- JSON text is YAML ----------------------------------------------------------
# Every JSON document is a YAML document, so what toJSON() writes must read
# the same through both readers.
set.seed(20261214)
word <- function() {
  paste(sample(c(letters, LETTERS, 0:9, " ", "-", "_", ":", "#", ",", "'", "\"", "\\", "/", "[", "]", "{", "}", "&",
                 "*", "!", "|", ">", "%", "@", "`", "\u00e9", "\u4e2d", "\U0001F600", "\t", "\n"),
               sample(0:8, 1), replace = TRUE), collapse = "")
}
leaf <- function() {
  switch(sample(8, 1),
         sample(c(-5:5, NA, .Machine$integer.max), sample(1:4, 1), replace = TRUE),
         round(c(rnorm(sample(1:4, 1)), 1e10, -2.5e-7, NA)[seq_len(sample(1:4, 1))], 6),
         sample(c(TRUE, FALSE, NA), sample(1:3, 1), replace = TRUE),
         vapply(seq_len(sample(1:3, 1)), function(i) word(), ""),
         sample(c("true", "null", "~", "1", "1.5", "yes", "no", "0x1F", ".inf", "- a", "a: b", "", " x ", "#c", "2026-12-14"),
                sample(1:3, 1)),
         NULL,
         data.frame(id = 1:3, name = c(word(), word(), word()), score = c(1.5, NA, -2), flag = c(TRUE, FALSE, NA)),
         matrix(1:6, 2))
}
tree <- function(depth) {
  if (depth == 0L || runif(1) < 0.3) return(leaf())
  out <- lapply(seq_len(sample(0:4, 1)), function(i) tree(depth - 1L))
  if (runif(1) < 0.6) names(out) <- make.unique(vapply(seq_along(out), function(i) paste0("k", word()), ""))
  out
}
mismatches <- 0L
first <- ""
for (i in 1:300) {
  x <- tree(4L)
  for (pretty in c(FALSE, TRUE)) {
    json <- as.character(toJSON(x, auto_unbox = (i %% 2L) == 0L, pretty = pretty, na = "null", digits = NA))
    for (simplify in c(TRUE, FALSE)) {
      a <- tryCatch(fromJSON(json, simplifyVector = simplify), error = function(e) e)
      b <- tryCatch(fromYAML(json, simplifyVector = simplify), error = function(e) e)
      if (inherits(a, "error") || inherits(b, "error") || !identical(a, b)) {
        mismatches <- mismatches + 1L
        if (!nzchar(first)) first <- paste0(substr(json, 1L, 300L), if (inherits(b, "error")) paste(" |", conditionMessage(b)))
      }
    }
  }
}
check(mismatches == 0L, paste0(mismatches, " of 1200 JSON texts read differently as YAML, first: ", first))

## ---- optional: under gctorture ---------------------------------------------------
if (nzchar(Sys.getenv("GLAZELITE_TEST_GCTORTURE"))) {
  yaml <- paste0("title: ", strrep("T", 80), "\nv: [1.5, .inf]\nk: 1\nk: 2\nrows:\n",
                 paste0("  - name: ", strrep("U", 70), 1:6, "\n    n: ", 1:6, "\n", collapse = ""))
  for (simplify in c(TRUE, FALSE)) {
    invisible(gctorture2(step = 1L))
    got <- try(quiet(fromYAML(yaml, simplifyVector = simplify)), silent = TRUE)
    warned <- try(warnings_of(fromYAML(yaml, simplifyVector = simplify)), silent = TRUE)
    invisible(gctorture2(step = 0L))
    junk <- lapply(1:3000, function(i) paste0(strrep(sample(letters, 1), sample(1:120, 1)), i))
    check(identical(got, quiet(fromYAML(yaml, simplifyVector = simplify))) && length(warned) == 1L &&
            grepl("more than once: 'k'", warned, fixed = TRUE),
          paste("gctorture: fromYAML(), simplifyVector =", simplify))
  }
}

if (length(problems)) {
  stop("failed checks:\n", paste0("  - ", problems, collapse = "\n"), call. = FALSE)
}
