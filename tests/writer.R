library(glazelite)
# Nothing to test where the package was built without its reader and writer;
# tests/availability.R covers that build.
if (!glazelite_available()) quit(save = "no", status = 0)

json <- function(...) as.character(toJSON(...))
stopifnot(identical(json(array(42), auto_unbox = TRUE), "[42]"))
stopifnot(identical(json(array(42, c(1, 1, 1)), auto_unbox = TRUE), "[[[42]]]"))
stopifnot(identical(json(I(42), auto_unbox = TRUE), "[42]"))
stopifnot(identical(json(array(1:8, c(2, 2, 2))),
                    "[[[1,5],[3,7]],[[2,6],[4,8]]]"))
stopifnot(identical(json(array(integer(), c(2, 0, 3))), "[[],[]]"))
stopifnot(identical(json(array(integer(), c(2, 3, 0))),
                    "[[[],[],[]],[[],[],[]]]"))
stopifnot(identical(json(array(integer(), c(0, 2, 3))), "[]"))

f <- factor(c("b", "c", NA), levels = c("a", "b", "c"))
stopifnot(identical(json(f), '["b","c",null]'))
stopifnot(identical(json(f, factor = "integer"), "[2,3,null]"))
stopifnot(identical(json(f, factor = "integer", na = "string"), '[2,3,"NA"]'))
stopifnot(identical(json(list(i = 1L, r = 2), auto_unbox = TRUE,
                         always_decimal = TRUE), '{"i":1,"r":2.0}'))
stopifnot(identical(json(matrix(c(1, 2), 1), always_decimal = TRUE),
                    "[[1.0,2.0]]"))
stopifnot(identical(json(c(NA_real_, NaN, Inf, -Inf), na = "string"),
                    '["NA","NaN","Inf","-Inf"]'))

# File and string paths must agree, including values across buffer flushes.
path <- tempfile(fileext = ".json")
x <- list(i = 1L, r = 2, factor = f, a = array(1:12000, c(2, 3, 2000)))
for (pretty in c(FALSE, TRUE)) {
  expected <- json(x, auto_unbox = TRUE, factor = "integer",
                   always_decimal = TRUE, pretty = pretty)
  if (pretty) expected <- paste0(expected, "\n")
  write_json(x, path, auto_unbox = TRUE, factor = "integer",
             always_decimal = TRUE, pretty = pretty, digits = NA)
  stopifnot(identical(readChar(path, file.info(path)$size, useBytes = TRUE), expected))
}

# Options apply to generated batches and each record stays on one line.
batch <- data.frame(code = factor(c("b", "c"), levels = c("a", "b", "c")),
                    value = c(1, 2))
n <- 0L
stream_out(function() {
  n <<- n + 1L
  if (n <= 2L) batch else NULL
}, path, factor = "integer", always_decimal = TRUE)
stopifnot(identical(readLines(path), rep(c('{"code":2,"value":1.0}',
                                         '{"code":3,"value":2.0}'), 2)))

# Rejected options must not replace a previously completed destination.
original <- readChar(path, file.info(path)$size, useBytes = TRUE)
for (options in list(list(always_decimal = NA), list(always_decimal = 1),
                     list(pretty = NA), list(pretty = c(TRUE, FALSE)),
                     list(factor = "invalid"), list(digits = -1), list(digits = c(1, 2)),
                     list(digits = numeric()), list(digits = "NA"))) {
  result <- try(do.call(write_json, c(list(x = x, path = path), options)), silent = TRUE)
  stopifnot(inherits(result, "try-error"))
  stopifnot(identical(readChar(path, file.info(path)$size, useBytes = TRUE), original))
}
unlink(path)

if (requireNamespace("jsonlite", quietly = TRUE)) {
  # Non-symmetric dimensions and distinct values expose dimension permutations.
  dims <- list(1L, 4L, c(2L, 3L), c(1L, 3L), c(3L, 1L), c(2L, 3L, 4L),
               c(2L, 1L, 3L, 4L), c(1L, 1L, 1L), c(0L, 2L), c(2L, 0L),
               c(2L, 0L, 3L), c(2L, 3L, 0L), c(0L, 2L, 3L))
  for (d in dims) {
    values <- seq_len(prod(d))
    for (v in list(values, as.double(values), values %% 2L == 0L,
                   as.character(values))) {
      a <- array(v, d)
      for (pretty in c(FALSE, TRUE)) {
        actual <- json(a, auto_unbox = TRUE, pretty = pretty)
        reference <- as.character(jsonlite::toJSON(a, auto_unbox = TRUE,
                                                    digits = NA, pretty = pretty))
        stopifnot(identical(actual, reference))
      }
    }
  }

  # Compare the scalar type distinction, factor codes, and all data-frame layouts.
  for (layout in c("rows", "columns", "values")) {
    for (pretty in c(FALSE, TRUE)) {
      actual <- json(batch, dataframe = layout, factor = "integer",
                      always_decimal = TRUE, pretty = pretty)
      reference <- as.character(jsonlite::toJSON(batch, dataframe = layout,
        factor = "integer", always_decimal = TRUE, digits = NA, pretty = pretty))
      stopifnot(identical(actual, reference))
    }
  }
  # Scientific notation and very large finite values must round-trip exactly.
  numbers <- c(pi, 1.2345678901234567, 1e-300, 1e100,
               .Machine$double.xmin, .Machine$double.xmax)
  stopifnot(identical(jsonlite::fromJSON(json(numbers, always_decimal = TRUE)), numbers))
}

# Data frames with matrix, list, and data-frame columns write one value per row.
nested <- data.frame(id = 1:2)
nested$m <- matrix(c(1L, 2L, 3L, 4L), 2)
nested$l <- list(1:2, "a")
nested$d <- data.frame(u = c(1.5, NA), v = c("p", "q"))
stopifnot(identical(json(nested),
  '[{"id":1,"m":[1,3],"l":[1,2],"d":{"u":1.5,"v":"p"}},{"id":2,"m":[2,4],"l":["a"],"d":{"v":"q"}}]'))
stopifnot(identical(json(nested[c("id", "m")], dataframe = "values"), "[[1,[1,3]],[2,[2,4]]]"))
stopifnot(identical(json(nested[c("id", "m")], dataframe = "columns"),
                    '{"id":[1,2],"m":[[1,3],[2,4]]}'))
first <- data.frame(id = 1:2)[, 0]
first$m <- matrix(1:6, 2)
first$id <- 1:2
stopifnot(identical(json(first), '[{"m":[1,3,5],"id":1},{"m":[2,4,6],"id":2}]'))
stream_out(first, path)
stopifnot(identical(readLines(path), c('{"m":[1,3,5],"id":1}', '{"m":[2,4,6],"id":2}')))
unlink(path)

# Malformed data frames are rejected instead of being read out of bounds.
ragged <- structure(list(a = 1:3, b = 1:2), class = "data.frame", row.names = 1:3)
unnamed <- structure(list(1:2), class = "data.frame", row.names = 1:2)
cube_ragged <- structure(list(a = array(1:8, c(2, 2, 2)), b = 1:3), class = "data.frame", row.names = 1:3)
for (x in list(ragged, unnamed, cube_ragged)) {
  stopifnot(inherits(try(json(x), silent = TRUE), "try-error"))
}
# An array column of more than two dimensions: each row is its slice, as in
# jsonlite (0.3.0 rejected it).
cube <- structure(list(a = array(1:8, c(2, 2, 2))), class = "data.frame", row.names = 1:2)
stopifnot(identical(json(cube), '[{"a":[[1,5],[3,7]]},{"a":[[2,6],[4,8]]}]'))

if (requireNamespace("jsonlite", quietly = TRUE)) {
  for (layout in c("rows", "columns", "values")) {
    stopifnot(identical(json(nested[c("id", "m", "l")], dataframe = layout),
                        as.character(jsonlite::toJSON(nested[c("id", "m", "l")],
                                                      dataframe = layout, digits = NA))))
  }
}

# Control characters in short and long strings must be validly escaped and round-trip
ctrl <- "a\x01b\x1fc\bd\fe\nf\rg\th\"i\\j"
stopifnot(validate(toJSON(ctrl)), identical(fromJSON(toJSON(ctrl)), ctrl))
df_ctrl <- data.frame(id = 1:2, s = c(ctrl, "plain-ascii-123"), stringsAsFactors = FALSE)
stopifnot(identical(fromJSON(toJSON(df_ctrl)), df_ctrl))

# A factor level that is NA (made with addNA()) is a missing value, as in
# jsonlite: left out of a record unless factors are written as integers.
na_level <- data.frame(id = 1:2)
na_level$v <- addNA(factor(c("A", NA)))
stopifnot(identical(json(na_level), '[{"id":1,"v":"A"},{"id":2}]'))
stopifnot(identical(json(na_level, pretty = TRUE),
                    '[\n  {\n    "id": 1,\n    "v": "A"\n  },\n  {\n    "id": 2\n  }\n]'))
stopifnot(identical(json(na_level, na = "string"), '[{"id":1,"v":"A"},{"id":2,"v":"NA"}]'))
stopifnot(identical(json(na_level, factor = "integer"), '[{"id":1,"v":1},{"id":2,"v":2}]'))
stopifnot(identical(json(na_level, dataframe = "columns"), '{"id":[1,2],"v":["A",null]}'))
stopifnot(identical(json(na_level, dataframe = "values"), '[[1,"A"],[2,null]]'))
stopifnot(identical(json(na_level$v), '["A",null]'))

# A time series is written as its values and an "mts" as its matrix, as in
# jsonlite; "matrix" and "array" as explicit classes change nothing.
stopifnot(identical(json(ts(1:4)), "[1,2,3,4]"))
stopifnot(identical(json(ts(c(1.5, NA, Inf)), na = "string"), '[1.5,"NA","Inf"]'))
stopifnot(identical(json(ts(c("a", NA))), '["a",null]'))
stopifnot(identical(json(ts(matrix(c(1.5, 2, 3, 4, 5, 6), 3, 2))),
                    "[[1.5,4],[2,5],[3,6]]"))
stopifnot(identical(json(list(y = ts(1:2)), auto_unbox = TRUE), '{"y":[1,2]}'))
stopifnot(identical(json(data.frame(a = 1:2, b = I(ts(3:4)))),
                    '[{"a":1,"b":3},{"a":2,"b":4}]'))
stopifnot(identical(json(structure(1:4, dim = c(2L, 2L), class = c("matrix", "array"))),
                    "[[1,3],[2,4]]"))
stopifnot(identical(json(structure(1:8, dim = c(2L, 2L, 2L), class = "array")),
                    "[[[1,5],[3,7]],[[2,6],[4,8]]]"))
stopifnot(identical(as.character(toTOML(list(s = ts(1:3)))), "s = [1, 2, 3]\n"))

# bit64::integer64 is written as exact integers. The vectors are made here
# without bit64: the bits of each double are a 64-bit integer, low word first.
int64 <- function(lo, hi) {
  bits <- writeBin(as.vector(rbind(as.integer(lo), as.integer(hi))), raw(),
                   endian = "little")
  structure(readBin(bits, "double", n = length(lo), endian = "little"),
            class = "integer64")
}
# 1, 2^53 + 1, -(2^53 + 1), 2^63 - 1, NA (the smallest 64-bit integer)
big <- int64(c(1L, 1L, -1L, -1L, 0L), c(0L, 2097152L, -2097153L, 2147483647L, NA))
# Without bit64 loaded, `[` would drop the class.
pick <- function(i) structure(unclass(big)[i], class = "integer64")
stopifnot(identical(json(big), "[1,9007199254740993,-9007199254740993,9223372036854775807,null]"))
stopifnot(identical(json(big, na = "string"),
                    '[1,9007199254740993,-9007199254740993,9223372036854775807,"NA"]'))
stopifnot(identical(json(big, digits = 2, always_decimal = TRUE),
                    "[1,9007199254740993,-9007199254740993,9223372036854775807,null]"))
stopifnot(identical(json(pick(2), auto_unbox = TRUE), "9007199254740993"))
stopifnot(identical(json(pick(5), auto_unbox = TRUE, na = "string"), '"NA"'))
stopifnot(identical(json(structure(numeric(), class = "integer64")), "[]"))
id_df <- data.frame(v = 1:2)
id_df$id <- pick(c(2, 5))
stopifnot(identical(json(id_df), '[{"v":1,"id":9007199254740993},{"v":2}]'))
stopifnot(identical(json(id_df, pretty = TRUE),
                    '[\n  {\n    "v": 1,\n    "id": 9007199254740993\n  },\n  {\n    "v": 2\n  }\n]'))
stopifnot(identical(json(id_df, na = "string"),
                    '[{"v":1,"id":9007199254740993},{"v":2,"id":"NA"}]'))
stopifnot(identical(json(id_df, dataframe = "columns"),
                    '{"v":[1,2],"id":[9007199254740993,null]}'))
stopifnot(identical(json(id_df, dataframe = "values"),
                    "[[1,9007199254740993],[2,null]]"))
path <- tempfile(fileext = ".ndjson")
stream_out(id_df, path, verbose = FALSE)
stopifnot(identical(readLines(path), c('{"v":1,"id":9007199254740993}', '{"v":2}')))
unlink(path)
stopifnot(identical(as.character(toTOML(list(id = pick(1:4)))),
                    "id = [1, 9007199254740993, -9007199254740993, 9223372036854775807]\n"))
stopifnot(identical(as.character(toYAML(list(id = pick(2)))), "id: 9007199254740993\n"))
stopifnot(grepl("missing value", tryCatch(toTOML(list(id = big)), error = conditionMessage)))
id_cells <- data.frame(v = 1:2)
id_cells$cell <- list(pick(5), pick(2))
stopifnot(identical(as.character(toTOML(list(rows = id_cells))),
                    "[[rows]]\nv = 1\n\n[[rows]]\nv = 2\ncell = 9007199254740993\n"))
stopifnot(identical(tryCatch(json(structure(1L, class = "integer64")), error = conditionMessage),
                    "invalid integer64"))
