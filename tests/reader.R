library(glazelite)
# Nothing to test where the package was built without its reader and writer;
# tests/availability.R covers that build.
if (!glazelite_available()) quit(save = "no", status = 0)

same <- function(txt, expected, ...) {
  actual <- fromJSON(txt, ...)
  if (!identical(actual, expected)) {
    stop("unexpected result for ", txt, ":\n",
         paste(utils::capture.output(str(actual)), collapse = "\n"))
  }
}
fails <- function(expr) inherits(try(expr, silent = TRUE), "try-error")

# Scalars
same("1", 1L)
same("1.5", 1.5)
same("true", TRUE)
same('"a"', "a")
same("null", NULL)
same("3000000000", 3e9)
same("2147483647", .Machine$integer.max)
same("-2147483648", -2147483648)  # R's integer NA bit pattern stays a double

# Arrays of scalars become atomic vectors, with NA for null
same("[1, 2, 3]", 1:3)
same("[1, 2.5]", c(1, 2.5))
same("[1, null, 3]", c(1L, NA, 3L))
same("[null, 1.5]", c(NA, 1.5))
same("[1, 3000000000]", c(1, 3e9))
same("[true, null, false]", c(TRUE, NA, FALSE))
same('["a", null, "b"]', c("a", NA, "b"))
same('["\\u2603", "a\\nb", "q\\"q"]', c("☃", "a\nb", "q\"q"))

# Arrays that are not uniform scalars stay lists
same("[]", list())
same("[null, null]", list(NULL, NULL))
same('[1, "a"]', list(1L, "a"))
same("[true, 1]", list(TRUE, 1L))
same("[[1, 2], [3]]", list(1:2, 3L))
same("[[1], [2]]", matrix(1:2, 2, 1))
same("[[1], [2]]", list(1L, 2L), simplifyMatrix = FALSE)
same("[1, [2]]", list(1L, 2L))
same("[1, 2]", list(1L, 2L), simplifyVector = FALSE)

# Objects keep their key order; the last duplicate key wins
same('{"b": 1, "a": [1.5, 2], "c": {"d": null}}',
     list(b = 1L, a = c(1.5, 2), c = list(d = NULL)))
same("{}", structure(list(), names = character()))
same('{"a": 1, "a": 2}', list(a = 2L))
same('{"my key": 1, "\\u2603": 2}', list("my key" = 1L, "☃" = 2L))

# Arrays of records become data frames
same('[{"a": 1, "b": "x"}, {"a": 2, "b": "y"}]',
     data.frame(a = 1:2, b = c("x", "y")))
same('[{"a": 1, "b": 2}, {"b": 3, "a": 4.5}]',
     data.frame(a = c(1, 4.5), b = 2:3))
same('[{"a": 1}, {"b": true}, {"c": "z", "a": null}]',
     data.frame(a = c(1L, NA, NA), b = c(NA, TRUE, NA), c = c(NA, NA, "z")))
same('[{"a": null}, {"a": null}]', data.frame(a = c(NA, NA)))
same('[{"my key": 1}]', data.frame("my key" = 1L, check.names = FALSE))
empty <- fromJSON("[{}, {}]")
stopifnot(is.data.frame(empty), identical(dim(empty), c(2L, 0L)))

# Records with fields of mixed scalar types stay lists of records
same('[{"a": 1}, {"a": "x"}]', list(list(a = 1L), list(a = "x")))
same('[{"a": 1}, 2]', list(list(a = 1L), 2L))
same('[{"a": [1]}, {"a": 1}, {"a": "x"}]', list(list(a = 1L), list(a = 1L), list(a = "x")))

# A data frame from its columns, which may be lists and data frames
frame <- function(...) {
  cols <- list(...)
  structure(cols, row.names = c(NA, -NROW(cols[[1]])), class = "data.frame")
}

# Fields that hold arrays become list columns, with NULL for a null or
# missing field
same('[{"a": [1, 2]}, {"a": [3]}]', frame(a = list(1:2, 3L)))
same('[{"id": 1, "tags": ["x", "y"]}, {"id": 2, "tags": []}, {"id": 3}, {"id": 4, "tags": null}]',
     frame(id = 1:4, tags = list(c("x", "y"), list(), NULL, NULL)))
same('[{"a": 1}, {"a": [2, 3]}, {"a": null}]', frame(a = list(1L, 2:3, NULL)))
same('[{"a": "x"}, {"a": ["y", "z"]}]', frame(a = list("x", c("y", "z"))))
same('[{"a": 1.5}, {"a": 2}, {"a": [3]}]', frame(a = list(1.5, 2L, 3L)))
same('[{"a": true}, {"b": 1}, {"a": [false]}]', frame(a = list(TRUE, NULL, FALSE), b = c(NA, 1L, NA)))
same('[{"a": [[1, 2], [3, 4]]}, {"a": [[5, 6]]}]',
     frame(a = list(matrix(1:4, 2, byrow = TRUE), matrix(5:6, 1))))
same('[{"a": [[1, 2], [3, 4]]}, {"a": [[5, 6]]}]', frame(a = list(list(1:2, 3:4), list(5:6))),
     simplifyMatrix = FALSE)
# Empty arrays take the type of the other values, unless one of them is NULL
same('[{"tags": ["x"]}, {"tags": []}]', frame(tags = list("x", character(0))))
same('[{"n": []}, {"n": [1.5]}, {"n": [2]}]', frame(n = list(numeric(0), 1.5, 2L)))
same('[{"a": [{"x": 1}, {"x": 2}]}, {"a": []}]', frame(a = list(data.frame(x = 1:2), data.frame())))
same('[{"a": []}, {"a": []}]', frame(a = list(list(), list())))

# Fields that hold objects become data frame columns
same('[{"a": {"b": 1}}]', frame(a = data.frame(b = 1L)))
same('[{"id": 1, "p": {"x": 1.5, "y": "u"}}, {"id": 2, "p": null}, {"id": 3}, {"id": 4, "p": {"y": "w", "z": [1, 2]}}]',
     frame(id = 1:4, p = frame(x = c(1.5, NA, NA, NA), y = c("u", NA, NA, "w"), z = list(NULL, NULL, NULL, 1:2))))
same('[{"p": {"q": {"x": 1}}}, {"p": {"q": {"x": 2}}}]', frame(p = frame(q = data.frame(x = 1:2))))
same('[{"p": null}, {"p": {}}, {"p": {"x": true}}]', frame(p = data.frame(x = c(NA, NA, TRUE))))
same('[{"p": {}}, {"p": {}}]',
     frame(p = structure(list(), names = character(0), row.names = c(NA, -2L), class = "data.frame")))

# Objects next to other values, and objects that cannot form a data frame,
# become a list column
same('[{"p": {"x": 1}}, {"p": 3}]', frame(p = list(list(x = 1L), 3L)))
same('[{"k": 1, "p": {"x": 1}}, {"p": [1, 2], "k": 2}]', frame(k = 1:2, p = list(list(x = 1L), 1:2)))
same('[{"p": {"x": 1}}, {"p": {"x": "s"}}]', frame(p = list(list(x = 1L), list(x = "s"))))
same('[{"p": {"q": {"x": 1}}}, {"p": {"q": 2}}]', frame(p = frame(q = list(list(x = 1L), 2L))))

# A key that repeats within a record keeps its last value
same('[{"a": 1, "a": 2}, {"a": 3}]', data.frame(a = 2:3))
same('[{"a": [1], "a": 2}, {"a": [3]}]', frame(a = list(2L, 3L)))
same('[{"p": {"x": 1}, "p": {"y": 2}}]', frame(p = list(list(y = 2L))))
same('[{"p": {"x": 1}, "p": null}, {"p": {"x": 2}}]', frame(p = list(NULL, list(x = 2L))))

# The switches still give lists of records
same('[{"a": [1, 2], "p": {"x": 1}}]', list(list(a = 1:2, p = list(x = 1L))), simplifyDataFrame = FALSE)
same('[{"a": [1, 2], "p": {"x": 1}}]', list(list(a = list(1L, 2L), p = list(x = 1L))), simplifyVector = FALSE)

# nestedDataFrame = FALSE: a field of objects is a list column of named lists
same('[{"id": 1, "p": {"x": 1}}, {"id": 2, "p": {"y": "b"}}, {"id": 3}, {"id": 4, "p": null}, {"id": 5, "p": {}}]',
     frame(id = 1:5, p = list(list(x = 1L), list(y = "b"), NULL, NULL, fromJSON("{}"))), nestedDataFrame = FALSE)
same('[{"id": 1, "p": {"x": 1}}, {"id": 2, "p": {"y": "b"}}, {"id": 3}]',
     frame(id = 1:3, p = frame(x = c(1L, NA, NA), y = c(NA, "b", NA))), nestedDataFrame = TRUE)
# Arrays stay list columns, and an array of records in one of them is still
# a data frame, whose own object fields follow the same argument
same('[{"a": [1, 2], "items": [{"k": 1, "o": {"z": 1}}, {"k": 2}], "p": {"q": {"z": 1}, "r": [{"k": 1}]}}]',
     frame(a = list(1:2), items = list(frame(k = 1:2, o = list(list(z = 1L), NULL))),
           p = list(list(q = list(z = 1L), r = data.frame(k = 1L)))), nestedDataFrame = FALSE)
same('{"rows": [{"p": {"x": 1}}, {"p": {"x": 2}}]}', list(rows = frame(p = list(list(x = 1L), list(x = 2L)))), nestedDataFrame = FALSE)
# Objects next to other values are a list column either way
same('[{"p": {"x": 1}}, {"p": [2]}, {"p": 3}]', frame(p = list(list(x = 1L), 2L, 3L)), nestedDataFrame = FALSE)
# No effect where no data frame is made, and only TRUE or FALSE is accepted
same('[{"p": {"x": 1}}]', list(list(p = list(x = 1L))), simplifyDataFrame = FALSE, nestedDataFrame = FALSE)
same('{"p": {"x": [1, 2]}}', list(p = list(x = 1:2)), nestedDataFrame = FALSE)
stopifnot(inherits(try(fromJSON("[1]", nestedDataFrame = NA), silent = TRUE), "try-error"),
          inherits(try(fromJSON("[1]", nestedDataFrame = "no"), silent = TRUE), "try-error"))

# What toJSON() writes for list and data frame columns reads back as it was
nested <- frame(id = 1:3, tags = list(c("a", "b"), "c", character(0)),
                p = frame(x = c(1.5, NA, 2.5), y = c("u", "v", NA)))
stopifnot(identical(fromJSON(toJSON(nested)), nested))

# Simplification switches
records <- '[{"a": 1, "b": "x"}, {"a": 2, "b": "y"}]'
same(records, list(list(a = 1L, b = "x"), list(a = 2L, b = "y")),
     simplifyDataFrame = FALSE)
same(records, list(list(a = 1L, b = "x"), list(a = 2L, b = "y")),
     simplifyVector = FALSE)
stopifnot(fails(fromJSON("[1]", simplifyVector = NA)),
          fails(fromJSON("[1]", simplifyDataFrame = "yes")))

# Simplification applies at every level
same('{"rows": [{"a": 1}, {"a": 2}], "n": 2}',
     list(rows = data.frame(a = 1:2), n = 2L))
same('[[{"a": 1}], [{"a": 2}, {"a": 3}]]',
     list(data.frame(a = 1L), data.frame(a = 2:3)))

# Strings R cannot represent are rejected with an error
stopifnot(fails(fromJSON('"a\\u0000b"')), fails(fromJSON('{"a\\u0000b": 1}')))

# Files give the same results as text
path <- tempfile(fileext = ".json")
for (txt in c("[1, null, 3]", records, '{"rows": [{"a": 1}, {"a": 2}], "n": 2}',
              '[{"a": [1, 2]}, {"a": [3]}]', "[]", "{}")) {
  writeLines(txt, path)
  for (sv in c(TRUE, FALSE)) for (sdf in c(TRUE, FALSE)) {
    stopifnot(identical(read_json(path, sv, sdf), fromJSON(txt, sv, sdf)))
  }
}

# A wide table round-trips with its column types
n <- 2000L
df <- data.frame(id = seq_len(n), x = seq_len(n) / 7, flag = seq_len(n) %% 3L == 0L,
                 label = sprintf("item-%d ☃", seq_len(n)))
df$x[5] <- NA
df$label[7] <- NA
write_json(df, path)
stopifnot(identical(read_json(path, simplifyVector = TRUE), df),
          identical(fromJSON(toJSON(df)), df))

# NDJSON: records are simplified together, or page by page with a handler
writeLines(c('{"a": 1, "b": "x"}', "", "   ", '{"a": 2}', '{"b": "z", "a": 3.5}'), path)
stopifnot(identical(stream_in(path),
                    data.frame(a = c(1, 2, 3.5), b = c("x", NA, "z"))))
stopifnot(identical(stream_in(path, simplifyDataFrame = FALSE),
                    list(list(a = 1L, b = "x"), list(a = 2L), list(b = "z", a = 3.5))))
pages <- list()
stream_in(path, handler = function(page) pages[[length(pages) + 1L]] <<- page,
          pagesize = 2L)
stopifnot(identical(pages, list(data.frame(a = 1L, b = "x"), data.frame(a = 2L),
                                data.frame(b = "z", a = 3.5))))
writeLines(c('{"id": 1, "tags": ["a"], "p": {"x": 1}}', '{"id": 2, "tags": [], "p": {"x": 2.5}}',
             '{"id": 3, "tags": ["b", "c"]}'), path)
stopifnot(identical(stream_in(path),
                    frame(id = 1:3, tags = list("a", character(0), c("b", "c")),
                          p = data.frame(x = c(1, 2.5, NA)))),
          identical(stream_in(file(path), verbose = FALSE), stream_in(path)),
          identical(stream_in(path, simplifyDataFrame = FALSE)[[2]],
                    list(id = 2L, tags = list(), p = list(x = 2.5))))
as_lists <- frame(id = 1:3, tags = list("a", character(0), c("b", "c")), p = list(list(x = 1L), list(x = 2.5), NULL))
pages <- list()
stream_in(path, handler = function(page) pages[[length(pages) + 1L]] <<- page, pagesize = 3L, nestedDataFrame = FALSE)
stopifnot(identical(stream_in(path, nestedDataFrame = FALSE), as_lists),
          identical(stream_in(file(path), verbose = FALSE, nestedDataFrame = FALSE), as_lists),
          identical(pages, list(as_lists)))
writeLines('[{"id": 1, "p": {"x": 1}}, {"id": 2, "p": {"y": "b"}}]', path)
stopifnot(identical(read_json(path, simplifyVector = TRUE, nestedDataFrame = FALSE),
                    frame(id = 1:2, p = list(list(x = 1L), list(y = "b")))),
          identical(fromJSON(path, nestedDataFrame = FALSE), read_json(path, simplifyVector = TRUE, nestedDataFrame = FALSE)),
          identical(read_json(path, simplifyVector = TRUE)$p, frame(x = c(1L, NA), y = c(NA, "b"))))
writeLines(c("1", "2", "3"), path)
stopifnot(identical(stream_in(path), 1:3))
writeLines(character(), path)
stopifnot(identical(stream_in(path), data.frame()))
writeLines(c('{"a": 1}', '{"a": '), path)
message <- tryCatch(stream_in(path), error = conditionMessage)
stopifnot(grepl("record 2", message, fixed = TRUE))
unlink(path)

if (requireNamespace("jsonlite", quietly = TRUE)) {
  # Shapes on which glazelite and jsonlite simplify alike.
  for (txt in c("[1, 2, 3]", "[1, 2.5, null]", '["a", null]', "[true, false]",
                records, '[{"a": 1}, {"b": true}]', '{"rows": [{"a": 1}], "n": 2}',
                '{"b": 1, "a": [1.5, 2], "c": {"d": "e"}}')) {
    stopifnot(isTRUE(all.equal(fromJSON(txt), jsonlite::fromJSON(txt))))
  }
  # jsonlite writes doubles with 15 significant digits, hence all.equal().
  stopifnot(isTRUE(all.equal(fromJSON(as.character(jsonlite::toJSON(df, digits = NA))), df)))
}

# Shared names cache must obey R copy-on-modify semantics
recs <- fromJSON('[{"a":1,"b":2},{"a":3,"b":4}]', simplifyDataFrame = FALSE)
names(recs[[1]])[1] <- "changed"
stopifnot(identical(names(recs[[1]]), c("changed", "b")),
          identical(names(recs[[2]]), c("a", "b")))

# Large objects (> 16 keys), including duplicate keys and nested large objects
keys25 <- paste0("k", seq_len(25L))
obj25_txt <- paste0("{", paste(sprintf('"%s":%d', keys25, seq_len(25L)), collapse = ","),
                    ',"k3":999}')
obj25 <- fromJSON(obj25_txt)
expected25 <- as.list(seq_len(25L))
names(expected25) <- keys25
expected25$k3 <- 999L
stopifnot(identical(obj25, expected25))

# Data frame edge cases: int->real promotion across gaps, all-null->typed, escaped keys
same('[{"a":1},{"b":"x"},{"a":2.5,"c":true}]',
     data.frame(a = c(1, NA, 2.5), b = c(NA, "x", NA), c = c(NA, NA, TRUE)))
same('[{"a":null},{"a":null},{"a":42}]', data.frame(a = c(NA_integer_, NA_integer_, 42L)))
same('[{"a\\"b":1},{"a\\"b":2}]', data.frame('a"b' = 1:2, check.names = FALSE))

# Strict number & unicode edge cases
stopifnot(
  identical(fromJSON("0"), 0L),
  identical(fromJSON("-0"), 0L),
  identical(fromJSON("1.0"), 1.0),
  identical(fromJSON("1e2"), 100L),
  identical(fromJSON("1e-2"), 0.01),
  identical(fromJSON('"\\uD83D\\uDE00"'), "\U0001F600"),
  fails(fromJSON("01")),
  fails(fromJSON("+1")),
  fails(fromJSON("1.")),
  fails(fromJSON("1e")),
  # Beyond the range of a double, as in jsonlite (0.1.2 rejected these).
  identical(fromJSON("1e500"), Inf),
  identical(fromJSON("[-1e500,1e-500]"), c(-Inf, 0)),
  fails(fromJSON('"\\uD800"')),
  fails(fromJSON('"a\nb"')),
  fails(fromJSON('[1,2,]')),
  fails(fromJSON('{"a":1,}'))
)

# NDJSON malformed string reports the failing record number
path2 <- tempfile(fileext = ".ndjson")
writeLines(c('{"a": "ok"}', '{"a": "unterminated'), path2)
msg2 <- tryCatch(stream_in(path2), error = conditionMessage)
stopifnot(grepl("record 2", msg2, fixed = TRUE))
unlink(path2)
