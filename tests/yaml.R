# fromYAML(), readYAML(), toYAML() and writeYAML(). The public YAML test
# suite is run by hand with tools/yaml-test.R; this script checks what that
# suite cannot: the R objects that come out, the warnings and the errors, the
# text that is written, and that what is written is read back.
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
# An anchor alone on its line: the content below it belongs to it wherever it
# stands behind the dash, and comment lines may come between. These guard the
# change in tools/glaze-patches/2-yaml-anchor-own-line.diff; without it the
# first rows give other values without an error and the last are errors.
alone <- list(
  c("D:\n- &a\n - 1\n",                                       '{"D":[[1]]}'),
  c("- &a\n - 1\n- &b\n - 2\n",                               '[[1],[2]]'),
  c("- &a\n  - 1\n- &b\n  - 2\n",                             '[[1],[2]]'),
  c("top:\n  - &a\n   - 1\n  - b\n",                          '{"top":[[1],"b"]}'),
  c("- &a\n- &b\n - 1\n",                                     '[null,[1]]'),
  c("- &a\n - 1\n - 2\n- *a\n",                               '[[1,2],[1,2]]'),
  c("- &a\n  - &b\n   - 1\n  - *b\n- *a\n",                   '[[[1],[1]],[[1],[1]]]'),
  c("x:\n  - &a\n\n   - 1\n  -   &b\n     - 2\n  - [*a, *b]\n", '{"x":[[1],[2],[[1],[2]]]}'),
  c("- - &a\n  - 1\n",                                         '[[null,1]]'),
  c("- &a\n  # c\n  - 1\n",                                    '[[1]]'),
  c("- &a\n # c\n\n # d\n - 1\n- 2\n",                        '[[1],2]'),
  c("- &a\n #c",                                               '[null]'),
  c("k: &a\n  # c\n  x: 1\n",                                  '{"k":{"x":1}}'),
  c("k: &a\n  # c1\n\n  # c2\n  - 1\n",                        '{"k":[1]}'),
  c("k: &a\n# c\nl: 1\n",                                     '{"k":null,"l":1}'),
  c("- &a\n k: 1\n- &b\n k: 2\n",                             '[{"k":1},{"k":2}]'),
  c("a:\n  b:\n  - &x\n   k: v\n   l: w\n  - *x\nc: 1\n",     '{"a":{"b":[{"k":"v","l":"w"},{"k":"v","l":"w"}]},"c":1}'),
  c("- k: &a\n  - 1\n",                                        '[{"k":[1]}]'),
  c("- &a\r\n - 1\r\n- 2\r\n",                               '[[1],2]'))
for (case in alone) {
  check(identical(fromYAML(case[[1]], simplifyVector = FALSE), fromJSON(case[[2]], simplifyVector = FALSE)),
        paste("an anchor alone on its line:", encodeString(case[[1]])))
}
check(grepl("^invalid YAML at line 3", message_of(fromYAML("- &a\n - 1\nk: 2\n"))),
      "an anchor alone on its line: content that leaves the sequence is still an error")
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

## ---- toYAML(): layout -------------------------------------------------------------
text <- function(x, ...) unclass(toYAML(x, ...))
# Written and read back.
turn <- function(x, ...) tryCatch(fromYAML(toYAML(x), ...), error = function(e) conditionMessage(e))
x <- list(title = "Example", n = 1L, ratio = 0.5, on = TRUE, tags = c("a", "b"),
          server = list(host = "localhost", ports = c(8001L, 8002L), limits = list(cpu = 4L)),
          user = data.frame(name = c("Ann", "Bob"), admin = c(TRUE, FALSE)),
          m = matrix(1:4, 2), mixed = list(1L, list(k = "v", l = list(1L, "x")), list(list(1L, list(2L)), "y")),
          none = list(), nomap = structure(list(), names = character()))
check(identical(text(x), paste0(
  'title: Example\n"n": 1\nratio: 0.5\n"on": true\ntags: [a, b]\n',
  'server:\n  host: localhost\n  ports: [8001, 8002]\n  limits:\n    cpu: 4\n',
  'user:\n  - name: Ann\n    admin: true\n  - name: Bob\n    admin: false\n',
  'm:\n  - [1, 3]\n  - [2, 4]\n',
  'mixed:\n  - 1\n  - k: v\n    l: [1, x]\n  - - - 1\n      - [2]\n    - "y"\n',
  'none: []\nnomap: {}\n')), "toYAML(): mappings and sequences as blocks, vectors on one line")
check(identical(text(1:3), "[1, 2, 3]\n") && identical(text("x"), "x\n") && identical(text(NULL), "null\n") && identical(text(list()), "[]\n") &&
        identical(text(TRUE), "true\n") && identical(text(c(a = 1, b = 2)), "[1.0, 2.0]\n") && identical(text(factor(c("u", "v"))), "[u, v]\n"),
      "toYAML(): a document that is no mapping")
check(identical(text(list(list(1L, 2L), list(3L, list(4L)))), "- [1, 2]\n- - 3\n  - [4]\n") &&
        identical(text(array(1:8, c(2, 2, 2))), "- - [1, 5]\n  - [3, 7]\n- - [2, 6]\n  - [4, 8]\n"), "toYAML(): sequences in sequences")
df <- data.frame(id = 1:3, name = c("a", NA, "c"), score = c(1.5, NA, Inf))
df$tags <- list(c("x", "y"), NULL, "z")
df$pos <- data.frame(x = c(1L, NA, 3L))
check(identical(text(df), paste0('- id: 1\n  name: a\n  score: 1.5\n  tags: [x, "y"]\n  pos:\n    x: 1\n',
                                 '- id: 2\n  name: null\n  score: null\n  tags: null\n  pos:\n    x: null\n',
                                 '- id: 3\n  name: c\n  score: .inf\n  tags: z\n  pos:\n    x: 3\n')),
      "toYAML(): a data frame is one mapping for each row, and a missing cell is null")
check(identical(turn(df), df), "toYAML(): a data frame with a list column and a nested data frame is not read back as it was")
check(identical(text(data.frame(a = 1:2, row.names = c("r1", "r2"))), "- a: 1\n  _row: r1\n- a: 2\n  _row: r2\n"), "toYAML(): row names")

## ---- toYAML(): keys and strings --------------------------------------------------
x <- list(1L, 2L, 3L, 4L, 5L, 6L, 7L, 8L, 9L, 10L, 11L, 12L)
names(x) <- c("bare_Key-1", "with space", "dot.ted", "", "caf\u00e9", "q\"uote", "back\\slash", "2026-12-14", "true", "a:b", "#c", "No\u00ebl")
check(identical(text(x), paste0('bare_Key-1: 1\nwith space: 2\ndot.ted: 3\n"": 4\ncaf\u00e9: 5\n"q\\"uote": 6\n"back\\\\slash": 7\n',
                                '"2026-12-14": 8\n"true": 9\n"a:b": 10\n"#c": 11\n"No\u00ebl": 12\n')), "toYAML(): plain and quoted keys")
check(identical(turn(x), x), "toYAML(): keys are not read back as they were")
strings <- list(plain = "x", words = "two words", quote = "say \"hi\"", slash = "C:\\path", lines = "one\ntwo\r\nthree", tab = "a\tb",
                control = "\001\002\037", del = "\177", accent = "caf\u00e9 \u65e5\u672c", astral = "\U0001F600", empty = "", space = " x", trail = "x ",
                looks = "2026-12-14", number = "1", yes = "yes", no = "No", null = "null", tilde = "~", colon = "a: b", hash = "a #b", q = "why?",
                comma = "a,b", dash = "- a", url = "https://example.com/a?b=c", path = "/usr/bin", email = "me@example.com", nel = "a\u0085b",
                ls = "a\u2028b", bom = "\ufeffa", nbsp = "a\u00a0b", it = "it's", star = "*a", pct = "50%")
check(identical(text(strings), paste0(
  'plain: x\nwords: two words\nquote: "say \\"hi\\""\nslash: "C:\\\\path"\nlines: "one\\ntwo\\r\\nthree"\ntab: "a\\tb"\n',
  'control: "\\u0001\\u0002\\u001F"\ndel: "\\u007F"\naccent: caf\u00e9 \u65e5\u672c\nastral: \U0001F600\nempty: ""\nspace: " x"\ntrail: "x "\n',
  'looks: "2026-12-14"\nnumber: "1"\n"yes": "yes"\n"no": "No"\n"null": "null"\ntilde: "~"\ncolon: "a: b"\nhash: "a #b"\nq: "why?"\n',
  'comma: "a,b"\ndash: "- a"\nurl: "https://example.com/a?b=c"\npath: /usr/bin\nemail: me@example.com\nnel: "a\\u0085b"\n',
  'ls: "a\\u2028b"\nbom: "\\uFEFFa"\nnbsp: "a\u00a0b"\nit: it\'s\nstar: "*a"\npct: "50%"\n')), "toYAML(): plain and quoted strings")
check(identical(turn(strings), strings), "toYAML(): strings are not read back as they were")
# What a reader of YAML 1.1 or 1.2 takes for another type is in quotes, and
# so is a word of that kind before a character beyond ASCII, which the yaml
# package (2.3.10) reads as the word.
other <- c("yes", "Yes", "YES", "no", "No", "NO", "on", "On", "ON", "off", "Off", "OFF", "y", "Y", "n", "N", "true", "True", "TRUE", "false",
           "False", "FALSE", "null", "Null", "NULL", "~", "", "inf", "Inf", "nan", "NaN", ".inf", "-.inf", ".nan", ".Inf", ".NAN", "Infinity",
           "1", "-1", "+1", "1.5", ".5", "1e3", "1E3", "0x1F", "0o17", "017", "0b101", "1_000", "1,000", "12:30", "12:30:00", "2026-12-14",
           "2026-12-14T10:00:00Z", "30 days", "<<", "=", "-", "?", ":", "---", "...", "|", ">", "!x", "&x", "*x", "@x", "`x", "%x", "#x",
           "[x]", "{x}", "'x'", "\"x\"", "x: y", "x #y", "x:", " x", "x ", "x\ty", "No\u00ebl", "yes\u65e5", "null\u00e9", "TRUE\u00e9")
check(all(vapply(other, function(s) identical(text(s), paste0(unclass(toJSON(unbox(s))), "\n")), NA)),
      "toYAML(): a string that a reader could take for something else is not in quotes")
check(identical(turn(other), other) && identical(turn(as.list(other), simplifyVector = FALSE), as.list(other)),
      "toYAML(): strings that look like other types are not read back as strings")
same_word <- c("yesterday", "nothing", "online", "offer", "nullable", "trueish", "falsehood", "infra", "nano", "yo", "x1", "e5", "No way", "a-b", "a.b",
               "a/b", "a b  c", "caf\u00e9", "\u00e9t\u00e9", "\u65e5\u672c", "x\u00e9no", "_x", "/x", "a~b", "a|b", "a&b", "a*b", "a!b", "a=b", "a+b", "f(x)")
check(all(vapply(same_word, function(s) identical(text(s), paste0(s, "\n")), NA)), "toYAML(): a string that every reader takes for a string is in quotes")
check(identical(turn(same_word), same_word), "toYAML(): plain strings are not read back as they were")
latin <- iconv("caf\u00e9", "UTF-8", "latin1")
check(identical(text(list(s = latin)), "s: caf\u00e9\n") && identical(Encoding(text(list(s = latin))), "UTF-8"), "toYAML(): a Latin-1 string is not written as UTF-8")
long <- structure(list(1L, list(k = 2L)), names = c(strrep("k", 3000), strrep("\u00e9", 1500)))
check(identical(turn(long), long) && identical(turn(list(long, "x"), simplifyVector = FALSE), list(long, "x")), "toYAML(): a key of more than 1024 characters is not read back")
check(identical(turn(strrep("ab c", 50000)), strrep("ab c", 50000)), "toYAML(): a string of 200,000 characters is not read back")

## ---- toYAML(): numbers, dates, missing values ---------------------------------------
check(identical(text(list(i = 1L, d = 1, big = 1e22, small = 1.5e-7, neg = -2.5, zero = 0, max = .Machine$integer.max, inf = Inf, ninf = -Inf,
                          nan = NaN, v = c(1, Inf, NaN, NA), l = c(TRUE, NA), s = c("a", NA), na = NA, null = NULL)),
                paste0('i: 1\nd: 1.0\nbig: 1.0e+22\nsmall: 1.5e-7\nneg: -2.5\nzero: 0.0\nmax: 2147483647\n"inf": .inf\nninf: -.inf\n"nan": .nan\n',
                       'v: [1.0, .inf, .nan, null]\nl: [true, null]\ns: [a, null]\nna: null\n"null": null\n')), "toYAML(): numbers and missing values")
x <- list(i = 1L, d = 1, big = 1e22, tiny = 5e-324, third = 1 / 3, huge = 1.7976931348623157e308, v = c(1, 2.5), w = c(1L, 2L), p = 2^53, n = -0.5,
          e = c(1e15, 1e16, 1e21, 1e-5, 1e-7, 123456789012), nf = c(Inf, -Inf, NaN, NA, 0), min = -.Machine$integer.max)
check(identical(turn(x), x), "toYAML(): integers and doubles do not keep their types and values")
check(identical(text(list(x = pi, y = 2), digits = 2), 'x: 3.14\n"y": 2.0\n'), "toYAML(): digits")
x <- list(d = as.Date("2026-12-14"), days = as.Date("2026-12-14") + 0:1, t = as.POSIXct("2026-12-14 10:00:00", tz = "UTC"),
          frac = as.POSIXct(1797242400.5, tz = "UTC"), there = as.POSIXct("2026-12-14 10:00:00", tz = "America/New_York"),
          lt = as.POSIXlt("2026-12-14 10:00:00", tz = "UTC"), far = as.Date(4e6), before = as.Date(-800000), tfar = as.POSIXct(4e11, tz = "UTC"),
          nad = as.Date(NA))
check(identical(text(x), paste0('d: 2026-12-14\ndays: [2026-12-14, 2026-12-15]\nt: 2026-12-14T10:00:00Z\nfrac: 2026-12-14T10:00:00.5Z\n',
                                'there: 2026-12-14T15:00:00Z\nlt: 2026-12-14T10:00:00Z\nfar: "12921-08-18"\nbefore: "-221-09-04"\n',
                                'tfar: "14645-06-30T15:06:40Z"\nnad: null\n')), "toYAML(): dates and times")
check(identical(turn(x), list(d = "2026-12-14", days = c("2026-12-14", "2026-12-15"), t = "2026-12-14T10:00:00Z", frac = "2026-12-14T10:00:00.5Z",
                              there = "2026-12-14T15:00:00Z", lt = "2026-12-14T10:00:00Z", far = "12921-08-18", before = "-221-09-04",
                              tfar = "14645-06-30T15:06:40Z", nad = NULL)), "toYAML(): dates and times are not read back as strings")
check(grepl("too far from 1970", message_of(toYAML(as.POSIXct(1e13, tz = "UTC"))), fixed = TRUE), "toYAML(): a time 300,000 years from now is written")
check(identical(text(list(f = factor(c("u", NA, "v")))), "f: [u, null, v]\n"), "toYAML(): a factor is not written as its labels")

## ---- toYAML(): R objects are read back as they were ----------------------------------
big <- data.frame(id = 1:2000, name = paste0("n", 1:2000), x = (1:2000) / 8, ok = rep(c(TRUE, FALSE), 1000))
objects <- list(
  1:5, c(1.5, 2, NA, Inf, -Inf, NaN), c(TRUE, NA, FALSE), c("a", NA, "yes", ""), 5L, 2, "x", TRUE, NULL,
  matrix(1:6, 2), matrix(c(1.5, NA, 3, 4), 2), matrix(letters[1:6], 3), matrix(c(TRUE, FALSE, NA, TRUE), 2), array(1:24, c(2, 3, 4)),
  data.frame(id = 1:4, name = c("a", NA, "c", "d"), score = c(1.5, NA, Inf, NaN), ok = c(TRUE, FALSE, NA, TRUE)),
  data.frame(a = 1:2, b = c(NA, NA)), data.frame(a = c(NA, 2L), b = c("x", "y")), data.frame(a = 1L, b = "x"), big,
  list(a = 1L, b = list(c = "x", d = c(1.5, 2.5))), list(1L, "a", TRUE, NULL), list(), structure(list(), names = character()),
  list(a = 1L, 2L), list(d = big[1:3, ], m = matrix((1:6) / 2, 2), s = c("a", "b"), n = NULL, deep = list(a = list(b = list(c = list(d = 1:3))))),
  list(x = list(), y = structure(list(), names = character()), z = list(list(), list(1L, list()))))
for (x in objects) check(identical(turn(x), x), paste("toYAML(): not read back as it was:", paste(deparse(x, nlines = 1L), collapse = "")))
# What is not kept is what toJSON() and fromJSON() do not keep either.
check(is.null(turn(NA)) && identical(turn(list(a = NA)), list(a = NULL)) && identical(turn(c(NA, NA)), list(NULL, NULL)) &&
        identical(turn(c(NA_integer_, NA_integer_)), list(NULL, NULL)) && identical(turn(data.frame(a = 1:2, b = NA_character_)), data.frame(a = 1:2, b = NA)) &&
        identical(turn(character()), list()) && identical(turn(data.frame(a = integer())), list()) &&
        identical(turn(list(1L, 2L)), 1:2) && identical(turn(list(list(a = 1L), list(a = 2L))), data.frame(a = 1:2)) &&
        identical(turn(c(a = 1, b = 2)), c(1, 2)) && identical(turn(I(1L)), 1L) && identical(turn(factor(c("u", "v"))), c("u", "v")),
      "toYAML(): what is not kept is not what the documentation lists")

## ---- toYAML(): arguments and errors ------------------------------------------------
check(identical(text(list(a = 1L, b = "x", c = 1:2, d = I(1L), e = I("x"))), "a: 1\nb: x\nc: [1, 2]\nd: [1]\ne: [x]\n"), "toYAML(): auto_unbox = TRUE and I()")
check(identical(text(list(a = 1L, b = "x", c = unbox(2L)), auto_unbox = FALSE), "a: [1]\nb: [x]\nc: 2\n"), "toYAML(): auto_unbox = FALSE and unbox()")
check(grepl("the name \"a\" occurs twice in the object", message_of(toYAML(list(a = 1L, a = 2L))), fixed = TRUE), "toYAML(): a name that occurs twice is written")
check(grepl("occurs twice in `t.u`", message_of(toYAML(list(t = list(u = list(k = 1L, k = 2L), z = 1L)))), fixed = TRUE), "toYAML(): a name twice in a nested list")
check(grepl("occurs twice in `a[2]`", message_of(toYAML(list(a = list(1L, list(k = 1L, k = 2L))))), fixed = TRUE), "toYAML(): a name twice in an item of a sequence")
many <- structure(as.list(1:40), names = c(paste0("k", 1:39), "k7"))
check(grepl("the name \"k7\" occurs twice", message_of(toYAML(many)), fixed = TRUE), "toYAML(): a name twice among 40")
check(identical(text(list(a = 1L, 2L)), 'a: 1\n"": 2\n') && grepl("occurs twice", message_of(toYAML(list(1L, a = 2L, 3L))), fixed = TRUE), "toYAML(): members without a name")
for (bad in list(list(f = function() 1), list(x = 1i), list(r = as.raw(1)), list(e = new.env()))) check(nzchar(message_of(toYAML(bad))), "toYAML(): an unsupported type is written")
broken <- "caf\xe9"
Encoding(broken) <- "UTF-8"
check(grepl("not valid UTF-8", message_of(toYAML(list(a = 1L, b = broken))), fixed = TRUE), "toYAML(): a string that is not valid UTF-8 is written")
check(grepl("not valid UTF-8", message_of(toYAML(structure(list(1L), names = broken))), fixed = TRUE), "toYAML(): a name that is not valid UTF-8 is written")
Encoding(broken) <- "bytes"
check(grepl("bytes", message_of(toYAML(list(b = broken))), fixed = TRUE), "toYAML(): a string marked as bytes is written")
check(identical(text(list(j = toJSON(list(x = 1L)), n = noquote("x"), y = toYAML(list(a = 1L)))), 'j: "{\\"x\\":[1]}"\n"n": x\n"y": "a: 1\\n"\n'),
      "toYAML(): JSON text, YAML text and noquote are not written as strings")
check(nzchar(message_of(toYAML(list(a = 1L), auto_unbox = NA))) && nzchar(message_of(toYAML(list(a = 1), digits = "x"))), "toYAML(): invalid arguments are accepted")
# fromYAML() reads 64 levels, and toYAML() writes no more.
nest <- function(n, inner, kind) {
  x <- inner
  for (i in seq_len(n)) x <- switch(kind, map = list(a = x), seq = list(x, "s"), if (i %% 2L) list(a = x) else list(x, "s"))
  x
}
for (kind in c("map", "seq", "mixed")) {
  check(identical(turn(nest(64L, 1L, kind), simplifyVector = FALSE), nest(64L, 1L, kind)) &&
          identical(turn(nest(63L, list(), kind), simplifyVector = FALSE), nest(63L, list(), kind)) &&
          identical(turn(nest(63L, list(1L, 2L), kind), simplifyVector = FALSE), nest(63L, list(1L, 2L), kind)),
        paste("toYAML(): 64 levels are not read back:", kind))
  for (x in list(nest(65L, 1L, kind), nest(64L, list(), kind), nest(64L, structure(list(), names = character()), kind), nest(64L, list(1L, 2L), kind))) {
    check(grepl("nested more than 64 levels deep at ", message_of(toYAML(x)), fixed = TRUE), paste("toYAML(): 65 levels are written:", kind))
  }
}
deep <- list(v = 1L)
for (i in 1:2300) deep <- list(a = deep)
check(nzchar(message_of(toYAML(deep))), "toYAML(): 2300 nested lists are written")
out <- toYAML(list(a = 1L, t = list(b = "x")))
check(inherits(out, "glazelite_yaml") && identical(utils::capture.output(print(out)), c("a: 1", "t:", "  b: x")), "toYAML(): class and print method")
check(identical(fromYAML(out), list(a = 1L, t = list(b = "x"))), "fromYAML() does not take what toYAML() returns")

## ---- writeYAML() -------------------------------------------------------------------
path <- tempfile(fileext = ".yaml")
x <- list(title = "caf\u00e9", v = 1:3, t = list(answer = "yes"), d = data.frame(a = 1:2, b = c("x", "y")))
back <- withVisible(writeYAML(x, path))
check(identical(back$value, path) && !back$visible, "writeYAML() does not return the path invisibly")
bytes <- readBin(path, "raw", file.size(path))
check(identical(bytes, charToRaw(enc2utf8(text(x)))) && !any(bytes == as.raw(13L)), "the file is not the text of toYAML() with line feeds")
check(identical(readYAML(path), x), "readYAML() of a written file")
check(nzchar(message_of(writeYAML(list(a = 1L, a = 2L), path))) && identical(readYAML(path), x), "a failed write changes the file")
writeYAML(list(a = 1L), path, auto_unbox = FALSE)
check(identical(readLines(path), "a: [1]"), "writeYAML() does not pass its arguments on")
check(length(list.files(dirname(path), pattern = paste0("^\\.", basename(path)), all.files = TRUE)) == 0L, "a temporary file is left behind")
unlink(path)
check(nzchar(message_of(suppressWarnings(writeYAML(list(a = 1L), file.path(tempdir(), "no-such-folder", "x.yaml"))))), "writing into a missing folder is no error")

## ---- write and read back: random lists ---------------------------------------------
# Lists in the form fromYAML(simplifyVector = FALSE) returns must come back
# identical, whatever their keys, strings and nesting.
set.seed(20261214)
parts <- c("a", "b", "key", "A-b_c", "with space", "dot.ted", "caf\u00e9", "\u65e5\u672c", "q\"uote", "back\\slash", "tab\there", "new\nline", "#", "=",
           "[x]", "{y}", "'", "1", "true", "inf", "2026-12-14", "\U0001F600", "\001", "\177", "", " ", ":", ": ", " #", "- ", "-", "? ", "?", "yes", "No",
           "ON", "y", "n", "~", "null", "Null", "0x1F", "0o17", "1e3", "1_000", ".inf", ".nan", ".5", "+1", "-1", "---", "...", "%", "@", "`", "!",
           "!!str", "&a", "*a", "|", ">", "\u0085", "\u2028", "\u2029", "\ufeff", "\u00a0", "{", "}", "[", "]", ",", "\r", "\t", "\r\n", "<<", "nan",
           "NaN", "Infinity", "false", "FALSE", "12:30:00", "0", "007", "1.5", "e5", "x:y", "http://a.b/c?d=e&f", "C:\\dir\\f.txt", "/usr/bin",
           "$HOME", "(x)", "a;b", "~x", "nullable", "trueish", "yesterday", "no way", "on top", "infra", "nano")
r_string <- function() paste(sample(parts, sample(0:3, 1L), TRUE), collapse = sample(c("", " ", "\n", "\"", "'"), 1L))
r_key <- function() paste(sample(parts, sample(1:2, 1L)), collapse = "")
r_scalar <- function() switch(sample(7L, 1L),
  sample(c(0L, -1L, .Machine$integer.max, -.Machine$integer.max, sample(1000000L, 1L)), 1L),
  sample(c(0, -1.5, 1e22, 1.5e-7, 1 / 3, 2^53, 5e-324, Inf, -Inf, NaN, 100, runif(1L) * 1e6, 1e-320, 1.7976931348623157e308, 1e15, 1e16, 1e21), 1L),
  r_string(), runif(1L) < 0.5, NULL, r_string(), r_string())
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
# The list with the name "" replaced, at every level.
named <- function(x) {
  if (!is.list(x)) return(x)
  if (!is.null(names(x))) names(x)[!nzchar(names(x))] <- "\u00a7"
  x[] <- lapply(x, named)
  x
}
for (i in 1:1500) {
  x <- if (i %% 5L) r_table(0L) else r_value(0L)
  yaml <- tryCatch(toYAML(x), error = function(e) NULL)
  back <- if (is.null(yaml)) "not written" else tryCatch(fromYAML(yaml, simplifyVector = FALSE), error = function(e) "not read", warning = function(w) "warning")
  check(identical(back, x), "a random list is not read back as it was written")
  # With the default arguments it is what fromJSON() gives for the same
  # list. JSON has no inf and nan, and toJSON() writes a member without a
  # name under its position, so the list is compared without them.
  if (!is.null(yaml) && is.list(x) && i %% 3L == 0L) {
    plain <- named(rapply(x, function(v) if (is.double(v) && !is.finite(v)) NULL else v, how = "replace"))
    json <- toJSON(plain, auto_unbox = TRUE, null = "null", always_decimal = TRUE)
    check(identical(tryCatch(fromYAML(toYAML(plain)), error = function(e) "not read"), fromJSON(json)),
          "a random list written as YAML is not read as the same list written as JSON")
  }
}

## ---- write and read back: random vectors, matrices and data frames ------------------
# With the default arguments these come back identical, alone and in lists.
words <- c("a", "yes", "No", "null", "", "1", "2026-12-14", "x: y", "caf\u00e9", "two words", "it's", "#", "~", "1e3", "line\nbreak", "No\u00ebl", "true",
           ".inf", "-", " lead")
# Some values missing, but never all of them: a column of nothing but NA
# comes back as a logical one.
holes <- function(v) {
  if (length(v) > 1L && runif(1L) < 0.5) v[sample(length(v), sample(length(v) - 1L, 1L))] <- NA
  v
}
r_column <- function(n) switch(sample(4L, 1L),
  holes(sample(c(-5L, 0L, 7L, .Machine$integer.max), n, TRUE)), holes(sample(c(-1.5, 0, 2, 1e22, 1 / 3, Inf, -Inf, NaN), n, TRUE)),
  holes(runif(n) < 0.5), holes(sample(words, n, TRUE)))
r_names <- function(n, from) make.unique(sample(from, n, TRUE))
r_frame <- function() {
  rows <- sample(1:8, 1L)
  cols <- sample(1:5, 1L)
  out <- lapply(seq_len(cols), function(j) r_column(rows))
  names(out) <- r_names(cols, c("id", "name", "y", "n", "with space", "caf\u00e9", "1", "x:y", "value"))
  as.data.frame(out, check.names = FALSE, stringsAsFactors = FALSE)
}
r_matrix <- function() {
  v <- switch(sample(4L, 1L), sample(-3:3, 12L, TRUE), sample(c(1.5, 2, 0, -1), 12L, TRUE), runif(12L) < 0.5, sample(letters, 12L, TRUE))
  matrix(v, sample(c(2L, 3L, 4L, 6L), 1L))
}
r_object <- function(depth = 0L) {
  switch(sample(if (depth > 2L) 1:4 else 1:6, 1L), r_frame(), r_column(sample(2:6, 1L)), r_matrix(),
         sample(list(1L, 2.5, "x", TRUE, "yes", NULL), 1L)[[1L]], r_members(depth), r_members(depth))
}
r_members <- function(depth) {
  k <- sample(1:4, 1L)
  out <- lapply(seq_len(k), function(i) r_object(depth + 1L))
  names(out) <- r_names(k, c("a", "b", "data", "n", "list", "cfg"))
  out
}
for (i in 1:600) {
  x <- r_object()
  check(identical(turn(x), x), "a random vector, matrix, data frame or list of them is not read back as it was written")
}

## ---- read, write and read again: documents ------------------------------------------
# What fromYAML() returns for a document is written by toYAML() so that it is
# read as the same object, and writing that again gives the same text.
documents <- c(vapply(same, function(pair) pair[[1]], ""),
               "a: yes\nb: No\nc: ~\nd: 1e3\ne: 0x1F\nf: 2026-12-14\ng: 12:30\nh: .inf\ni: -.Inf\nj: .NaN\nk: 007\nl: '007'\nm: \"\"\nn: null\n",
               "- name: Ann\n  tags: [a, b]\n  pos: {x: 1, y: 2.5}\n- name: Bob\n  tags: []\n  pos: {x: 3}\n",
               "text: |\n  one\n  two\nfolded: >\n  one\n  two\n\nkeep: |+\n  x\n\nstrip: |-\n  y\n", "? [a, b]\n: 1\n1: x\ntrue: y\n~: z\n",
               "base: &b {x: 1, y: [1, 2]}\nuse: *b\nmerge:\n  <<: *b\n  z: 3\n", "\"multi\\nline\": \"tab\\there\"\n",
               "- 1\n- 1.5\n- x\n- true\n- null\n- [1, x]\n- {a: 1}\n", "42\n", "plain text\n", "[]\n", "{}\n", "", "---\n- a\n- b\n...\n")
# A sequence of one value inside a list is read as a vector of length one,
# which is written as a single value, so these are the same after reading
# with simplifyVector = FALSE only. toJSON() and fromJSON() are no different.
one_item <- c(vapply(alone, function(case) case[[1]], ""), "[1, [2, [3, [4, {a: [5]}]]]]\n")
for (document in c(documents, one_item)) {
  for (simplify in c(FALSE, if (document %in% documents) TRUE)) {
    first <- fromYAML(document, simplifyVector = simplify)
    written <- tryCatch(toYAML(first), error = function(e) NULL)
    second <- if (is.null(written)) "not written" else tryCatch(fromYAML(written, simplifyVector = simplify), error = function(e) "not read")
    check(identical(second, first), paste("read, write, read:", encodeString(substr(document, 1L, 60L)), "simplifyVector =", simplify))
    check(!is.null(written) && identical(unclass(toYAML(second)), unclass(written)), paste("the second writing differs:", encodeString(substr(document, 1L, 60L))))
  }
  # With the default arguments the object is the same from the second reading on.
  once <- fromYAML(toYAML(fromYAML(document)))
  check(identical(fromYAML(toYAML(once)), once), paste("read and written twice:", encodeString(substr(document, 1L, 60L))))
}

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
  x <- list(title = strrep("T", 80), n = c(1.5, Inf, NA), sub = list(k = strrep("K", 70), day = as.Date("2026-12-14")),
            d = data.frame(name = paste0(strrep("U", 70), 1:6), at = as.POSIXct(1797242400 + 1:6, tz = "UTC"), v = c(1L, NA, 3:6)))
  invisible(gctorture2(step = 1L))
  got <- try(unclass(toYAML(x)), silent = TRUE)
  invisible(gctorture2(step = 0L))
  junk <- lapply(1:3000, function(i) paste0(strrep(sample(letters, 1), sample(1:120, 1)), i))
  check(identical(got, unclass(toYAML(x))), "gctorture: toYAML()")
}

# ---- found by a review before 0.3.0 -----------------------------------------------

# "..." before the first document ends nothing: the document behind it is
# read, and is not dropped.
check(identical(fromYAML("...\na: 1\n"), list(a = 1L)), "document end marker before the document")
check(identical(fromYAML("# c\n...\n...\n---\na: 1\n"), list(a = 1L)), "document end markers, then ---")
check(is.null(fromYAML("...\n")), "a document end marker alone")
check(nzchar(message_of(fromYAML("%YAML 1.2\n...\n"))), "a directive without a document")
check(identical(fromYAML("... # c\na: 1\n"), list(a = 1L)), "document end marker with a comment before the document")
check(grepl("at line 1", message_of(fromYAML("... foo\na: 1\n"))), "text behind a document end marker before the document")
check(grepl("at line 2", message_of(fromYAML("a: 1\n... foo\n"))), "text behind a document end marker")
check(identical(fromYAML("a: 1\n...\n"), list(a = 1L)), "document end marker behind the document")
check(grepl("holds 2 documents.*begins at line 3", message_of(fromYAML("a: 1\n...\nb: 2\n"))), "content behind a closed document")
check(grepl("at line 3", message_of(fromYAML("...\na: 1\n  b: 2\n"))), "line of an error behind a document end marker")

# A line of blanks between an anchor that stands alone and its value.
check(identical(fromYAML("a: &x\n  \n  1\nb: *x\n"), list(a = 1L, b = 1L)), "anchor, line of spaces, value")
check(identical(fromYAML("a: &x\n  \t \n  1\nb: *x\n"), list(a = 1L, b = 1L)), "anchor, line of spaces and tabs, value")
check(identical(fromYAML("a: &x\n\n  # c\n \n  [1, 2]\nb: *x\n"), list(a = 1:2, b = 1:2)), "anchor, blank and comment lines, value")

# ---- found by a second review before 0.3.0 ----------------------------------------

# Only the numbers of the core schema are numbers; the whole scalar must match.
local({
  strings <- c("001_002", "1_000", "1__0", "1_", "0b11", "0B11", "0O17", "0o_17", "0X1F", "0x_1F",
               "0x1_F", "0x1g", "-0x1F", "+0x1F", "-0o17", "1_000.5", "1e3_0", "0o8", "0x", "1e", "-.nan")
  for (s in strings)
    check(identical(fromYAML(paste0("v: ", s))$v, s), paste("not a number of the core schema:", s))
  check(identical(fromYAML("[0b11, 1_000]"), c("0b11", "1_000")), "YAML 1.1 numbers in a flow sequence")
  check(identical(names(fromYAML("0b11: a\n1_0: b\n")), c("0b11", "1_0")), "YAML 1.1 numbers as keys")
  numbers <- list("123" = 123L, "-123" = -123L, "+123" = 123L, "001" = 1L, "0o17" = 15L, "0x1F" = 31L,
                  "0x1f" = 31L, "1.5" = 1.5, "1." = 1, "-1." = -1, ".5" = 0.5, "+.5" = 0.5, "1e3" = 1000,
                  "1E3" = 1000, "1e+3" = 1000, "1.5e-3" = 0.0015, "-0" = 0L, "0xFFFFFFFFFFFFFFFF" = 18446744073709551615)
  for (s in names(numbers))
    check(identical(fromYAML(paste0("v: ", s))$v, numbers[[s]]), paste("a number of the core schema:", s))
})

# A block scalar takes a line break at its end only where the input has one.
local({
  for (op in c("|", "|+", ">", ">+", "|-", ">-")) {
    check(identical(fromYAML(paste0("text: ", op, "\n  abc"))$text, "abc"), paste("block scalar without a final line break:", op))
    check(identical(fromYAML(paste0("text: ", op, "\n  abc\n  def"))$text, if (op %in% c(">", ">+", ">-")) "abc def" else "abc\ndef"),
          paste("block scalar of two lines without a final line break:", op))
  }
  check(identical(fromYAML("text: |\n  abc\n")$text, "abc\n"), "literal block scalar with a final line break")
  check(identical(fromYAML("text: |+\n  abc\n\n")$text, "abc\n\n"), "kept block scalar with an empty line")
  check(identical(fromYAML("text: |+\n  abc\n  ")$text, "abc\n"), "kept block scalar, then blanks without a line break")
  check(identical(fromYAML("text: >\n  abc\n")$text, "abc\n"), "folded block scalar with a final line break")
  check(identical(fromYAML("text: |-\n  abc\n")$text, "abc"), "stripped block scalar with a final line break")
  check(identical(fromYAML("a: |\n  abc\nb: 1"), list(a = "abc\n", b = 1L)), "block scalar followed by a key")
  check(identical(fromYAML("|\n abc"), "abc"), "block scalar as the document, without a final line break")
  check(identical(fromYAML("text: |\n  abc\r\n")$text, "abc\n"), "block scalar with a final CR LF")
})

# Single pairs in a flow sequence, as in YAML 1.2.2 example 7.14.
local({
  check(identical(fromYAML("x: [a: 1, b: 2]", simplifyVector = FALSE), list(x = list(list(a = 1L), list(b = 2L)))),
        "single pairs in a flow sequence")
  check(identical(fromYAML("x: [a: 1, b: 2, c]", simplifyVector = FALSE), list(x = list(list(a = 1L), list(b = 2L), "c"))),
        "single pairs and a scalar in a flow sequence")
  check(identical(fromYAML("[a: [1, 2], b: {c: d}]", simplifyVector = FALSE),
                  list(list(a = list(1L, 2L)), list(b = list(c = "d")))), "single pairs with collections as values")
  check(identical(fromYAML("[1: x, true: y]", simplifyVector = FALSE), list(list(`1` = "x"), list(`true` = "y"))),
        "single pairs with keys that are not strings")
  check(identical(fromYAML("[[1, 2]: x]", simplifyVector = FALSE), list(list(`[1,2]` = "x"))),
        "single pair with a sequence as its key")
  check(identical(fromYAML("x: [a: 1, b: 2]"), list(x = data.frame(a = c(1L, NA), b = c(NA, 2L)))),
        "single pairs in a flow sequence, simplified")
  check(identical(fromYAML("[a: 1, c, b: 2]", simplifyVector = FALSE), list(list(a = 1L), "c", list(b = 2L))),
        "single pairs around a scalar")
  check(identical(fromYAML("{x: [a: 1, b: 2]}", simplifyVector = FALSE), list(x = list(list(a = 1L), list(b = 2L)))),
        "single pairs in a flow sequence in a flow mapping")
  check(identical(fromYAML("[a: 1, a: 2]", simplifyVector = FALSE), list(list(a = 1L), list(a = 2L))),
        "single pairs with the same key")
  check(nzchar(message_of(fromYAML("x: [a\n: 1]"))), "a single pair that spans lines")
  check(nzchar(message_of(fromYAML("[a: b: c]"))), "a single pair whose value is a pair")
  check(nzchar(message_of(fromYAML("[a: 1, b: c: d]"))), "a second single pair whose value is a pair")
})

if (length(problems)) {
  stop("failed checks:\n", paste0("  - ", problems, collapse = "\n"), call. = FALSE)
}
