# Compares the reader and the writer with the results recorded from the
# released glazelite 0.1.2 (see tools/make-test-fixtures.R). A rewrite of
# either must not change what users get. The one intended change is checked
# as closely: records whose fields hold arrays or objects are a data frame
# since 0.2.0 and were a list of records before. The same rule is checked
# for nestedDataFrame = FALSE.
library(glazelite)
# Nothing to test where the package was built without its reader and writer;
# tests/availability.R covers that build.
if (!glazelite_available()) quit(save = "no", status = 0)

fixture <- readRDS(file.path("fixtures", "v0.1.2.rds"))
failed <- function(x) inherits(x, "fixture_error")
try1 <- function(expr) tryCatch(expr, error = function(e) structure("ERROR", class = "fixture_error"))
brief <- function(x) {
  x <- gsub("\n", "\\\\n", paste(x, collapse = " "))
  if (nchar(x) > 100) paste0(substr(x, 1, 100), "...") else x
}
problems <- character()
note <- function(what, input) problems <<- c(problems, sprintf("%s: %s", what, brief(input)))

# Reader: every input, with every combination of simplification flags.
reader <- fixture$reader
parse1 <- function(s, f) fromJSON_text(s, simplifyVector = f[1], simplifyDataFrame = f[2], simplifyMatrix = f[3])
# fromJSON() treats a string that names an existing file as a path, so call
# the parser for text directly.
fromJSON_text <- function(s, simplifyVector, simplifyDataFrame, simplifyMatrix, nestedDataFrame = TRUE) {
  .Call(get("glazelite_from_json", asNamespace("glazelite")), s, simplifyVector, simplifyDataFrame, simplifyMatrix, nestedDataFrame, FALSE)
}

# How records become a data frame, written in R. `u` is a document read
# without simplification and `s` the same document read with simplifyVector
# but without simplifyDataFrame; neither depends on the rule. With
# `nested = FALSE` this is the rule of 0.1.2, where only scalars could be
# columns: in that form it has to reproduce every recorded result. With
# `objects = FALSE` it is the rule for nestedDataFrame = FALSE, where a
# field of objects is a list column.
is_object <- function(u) is.list(u) && !is.null(names(u))
is_array <- function(u) is.list(u) && is.null(names(u))
kind_of <- function(v) {
  if (is.null(v)) "null" else if (is_object(v)) "object" else if (is_array(v)) "array"
  else if (is.character(v)) "string" else if (is.logical(v)) "boolean" else "number"
}
field <- function(record, key) {
  i <- match(key, names(record))
  if (is.na(i)) NULL else record[[i]]
}
# In a list column, empty arrays take the type of their neighbours.
fill_empty <- function(x) {
  empty <- vapply(x, identical, NA, list())
  if (any(empty) && !all(empty)) {
    rest <- x[!empty]
    if (all(vapply(rest, is.data.frame, NA))) {
      x[empty] <- list(data.frame())
    } else if (all(vapply(rest, function(z) is.atomic(z) && !is.null(z) && is.null(dim(z)), NA))) {
      x[empty] <- list(vector(typeof(rest[[1]]), 0))
    }
  }
  x
}
# NULL when the records stay a list: a field with scalars of different types.
records <- function(u, s, nested, objects = TRUE) {
  n <- length(u)
  keys <- unique(unlist(lapply(u, names)))
  cols <- vector("list", length(keys))
  for (j in seq_along(keys)) {
    uv <- lapply(u, field, keys[j])
    sv <- lapply(s, field, keys[j])
    kind <- vapply(uv, kind_of, "")
    here <- kind[kind != "null"]
    scalars <- here %in% c("string", "boolean", "number")
    if (length(unique(here[scalars])) > 1) return(NULL)
    as_list <- function() {
      out <- vector("list", n)
      for (i in which(kind != "null")) out[i] <- list(frames(uv[[i]], sv[[i]], nested, objects))
      fill_empty(out)
    }
    cols[[j]] <- if (!length(here)) {
      rep(NA, n)
    } else if (all(scalars)) {
      sv[kind == "null"] <- list(NA)
      unlist(sv)
    } else if (!nested) {
      return(NULL)
    } else if (objects && all(here == "object")) {
      none <- structure(list(), names = character())
      uv[kind == "null"] <- list(none)
      sv[kind == "null"] <- list(none)
      sub <- records(uv, sv, nested, objects)
      if (is.null(sub)) as_list() else sub
    } else {
      as_list()
    }
  }
  structure(cols, names = if (length(keys)) keys else character(), row.names = c(NA, -n), class = "data.frame")
}
frames <- function(u, s, nested, objects = TRUE) {
  if (is_array(u) && is.list(s) && length(u) && all(vapply(u, is_object, NA))) {
    df <- records(u, s, nested, objects)
    if (!is.null(df)) return(df)
  }
  if (is.list(u) && is.list(s)) for (i in seq_along(u)) s[i] <- list(frames(u[[i]], s[[i]], nested, objects))
  s
}

# Also intended (as in jsonlite): numbers beyond the range of a double are
# read as Inf, -Inf or 0, and a UTF-8 byte-order mark at the start of the
# text is skipped with a warning. 0.1.2 rejected both.
starts_with_bom <- function(s) {
  r <- charToRaw(s)
  length(r) >= 3L && identical(r[1:3], as.raw(c(0xef, 0xbb, 0xbf)))
}
beyond_double <- function(s) {
  tokens <- tryCatch(regmatches(s, gregexpr("-?(0|[1-9][0-9]*)(\\.[0-9]+)?([eE][+-]?[0-9]+)?", s,
                                            useBytes = TRUE))[[1]],
                     error = function(e) character())
  any(vapply(tokens, function(t) {
    v <- suppressWarnings(as.numeric(t))
    !is.na(v) && (is.infinite(v) || (v == 0 && grepl("[1-9]", sub("[eE].*", "", t))))
  }, NA))
}
newly_accepted <- function(s) starts_with_bom(s) || beyond_double(s)
quiet_bom <- function(expr) withCallingHandlers(expr, warning = function(w) {
  if (identical(conditionMessage(w), "JSON string contains (illegal) UTF8 byte-order-mark!"))
    invokeRestart("muffleWarning")
})

for (j in seq_along(reader$flags)) {
  f <- reader$flags[[j]]
  for (i in seq_along(reader$inputs)) {
    expected <- reader$results[[j]][[i]]
    actual <- try1(quiet_bom(parse1(reader$inputs[i], f)))
    if (failed(expected) && !failed(actual) && newly_accepted(reader$inputs[i])) {
      next
    } else if (failed(expected) != failed(actual)) {
      note(if (failed(actual)) "reader now rejects" else "reader now accepts", reader$inputs[i])
    } else if (failed(actual) || !f[2]) {
      if (!identical(actual, expected)) note("reader result changed", reader$inputs[i])
      if (!identical(try1(quiet_bom(fromJSON_text(reader$inputs[i], f[1], f[2], f[3], nestedDataFrame = FALSE))), expected))
        note("nestedDataFrame matters without a data frame", reader$inputs[i])
    } else {
      u <- parse1(reader$inputs[i], c(FALSE, FALSE, FALSE))
      s <- parse1(reader$inputs[i], c(TRUE, FALSE, f[3]))
      if (!identical(frames(u, s, FALSE), expected)) note("the rule of 0.1.2 does not give its result", reader$inputs[i])
      if (!identical(actual, frames(u, s, TRUE))) note("reader result changed", reader$inputs[i])
      as_lists <- try1(fromJSON_text(reader$inputs[i], f[1], f[2], f[3], nestedDataFrame = FALSE))
      if (!identical(as_lists, frames(u, s, TRUE, objects = FALSE))) note("reader result with nestedDataFrame = FALSE", reader$inputs[i])
    }
  }
}

# validate() must agree with the parser, except for \u0000, which is valid
# JSON that R strings cannot hold.
for (i in seq_along(reader$inputs)) {
  s <- reader$inputs[i]
  parses <- !failed(reader$results[[2]][[i]])
  # validate() rejects a byte-order mark, as jsonlite's does.
  if (!parses && newly_accepted(s))
    parses <- !starts_with_bom(s) && !failed(try1(parse1(s, reader$flags[[2]])))
  if (!isTRUE(as.logical(validate(s)) == parses) && !grepl("\\u0000", s, fixed = TRUE)) note("validate() disagrees with fromJSON()", s)
}

# NDJSON
ndjson <- fixture$ndjson
for (j in seq_along(ndjson$flags)) {
  f <- ndjson$flags[[j]]
  for (i in seq_along(ndjson$inputs)) {
    actual <- try1(stream_in(textConnection(ndjson$inputs[[i]]), simplifyVector = f[1], simplifyDataFrame = f[2], simplifyMatrix = f[3]))
    expected <- ndjson$results[[j]][[i]]
    if (f[2] && !identical(actual, expected)) {
      # The same change as above, for lines that are all objects.
      lines <- grep("[^ \t\r]", ndjson$inputs[[i]], value = TRUE)
      u <- try1(lapply(lines, parse1, c(FALSE, FALSE, FALSE)))
      s <- try1(lapply(lines, parse1, c(TRUE, FALSE, f[3])))
      if (!failed(u) && !failed(s) && all(vapply(u, is_object, NA))) {
        old <- records(u, s, FALSE)
        if (is.null(old)) old <- Map(function(x, y) frames(x, y, FALSE), u, s)
        if (identical(old, expected)) {
          expected <- records(u, s, TRUE)
          if (is.null(expected)) expected <- Map(function(x, y) frames(x, y, TRUE), u, s)
        }
      }
    }
    if (!identical(actual, expected)) note("stream_in() result changed", ndjson$inputs[[i]])
    # nestedDataFrame = FALSE gives the same as applying its rule to the lines.
    as_lists <- try1(stream_in(textConnection(ndjson$inputs[[i]]), simplifyVector = f[1], simplifyDataFrame = f[2], simplifyMatrix = f[3],
                               nestedDataFrame = FALSE))
    if (f[2] && !failed(actual) && is.data.frame(actual)) {
      lines <- grep("[^ \t\r]", ndjson$inputs[[i]], value = TRUE)
      u <- lapply(lines, parse1, c(FALSE, FALSE, FALSE))
      s <- lapply(lines, parse1, c(TRUE, FALSE, f[3]))
      if (!identical(as_lists, records(u, s, TRUE, objects = FALSE))) note("stream_in() result with nestedDataFrame = FALSE", ndjson$inputs[[i]])
    } else if (!identical(as_lists, actual)) {
      note("nestedDataFrame matters without a data frame in stream_in()", ndjson$inputs[[i]])
    }
  }
}

# Writer: every object with every set of options must give the same text.
# The one intended change: where names repeat in a list or data frame, the
# keys are made unique as jsonlite does ("a", "a.1"). For such objects the
# text must be the same apart from the keys, and the keys are those that
# make.unique() gives (tests/parity-writer.R checks them against jsonlite).
repeats_names <- function(x) {
  if (!is.list(x)) return(FALSE)
  nm <- names(x)
  if (!is.null(nm)) {
    nm[is.na(nm) | nm == ""] <- as.character(seq_along(nm))[is.na(nm) | nm == ""]
    if (anyDuplicated(nm)) return(TRUE)
  }
  any(vapply(x, repeats_names, NA))
}
without_keys <- function(s) gsub('"(?:[^"\\\\]|\\\\.)*"(\\s*):', '"\\1:', s, perl = TRUE)
writer <- fixture$writer
for (j in seq_along(writer$options)) {
  for (i in seq_along(writer$objects)) {
    expected <- writer$results[[j]][[i]]
    # Also intended: as in jsonlite, character row names that are all digits
    # are not written without rownames = TRUE, and that holds for the empty
    # row names of a data frame without rows.
    obj <- writer$objects[[i]]
    if (is.data.frame(obj) && nrow(obj) == 0L && is.character(attr(obj, "row.names")) &&
        !isTRUE(writer$options[[j]]$rownames) && !failed(expected)) {
      expected <- sub(',"_row":[]', "", expected, fixed = TRUE)
    }
    actual <- try1(as.character(do.call(toJSON, c(list(writer$objects[[i]]), writer$options[[j]]))))
    if (!identical(actual, expected) && !failed(actual) && !failed(expected) &&
        repeats_names(writer$objects[[i]]) &&
        identical(without_keys(actual), without_keys(expected))) {
      next
    }
    if (!identical(actual, expected)) {
      note(sprintf("toJSON() output changed (options %s)", brief(deparse(writer$options[[j]]))),
           if (failed(expected)) "an input that used to fail" else expected)
    }
  }
}

if (length(problems)) {
  shown <- utils::head(unique(problems), 40)
  stop(length(problems), " difference(s) from glazelite ", fixture$version, ":\n  ", paste(shown, collapse = "\n  "), call. = FALSE)
}
