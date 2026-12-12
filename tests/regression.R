# Compares the reader and the writer with the results recorded from the
# released glazelite 0.1.2 (see tools/make-test-fixtures.R). A rewrite of
# either must not change what users get.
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
fromJSON_text <- function(s, simplifyVector, simplifyDataFrame, simplifyMatrix) {
  .Call(get("glazelite_from_json", asNamespace("glazelite")), s, simplifyVector, simplifyDataFrame, simplifyMatrix)
}
for (j in seq_along(reader$flags)) {
  for (i in seq_along(reader$inputs)) {
    expected <- reader$results[[j]][[i]]
    actual <- try1(parse1(reader$inputs[i], reader$flags[[j]]))
    if (failed(expected) != failed(actual)) {
      note(if (failed(actual)) "reader now rejects" else "reader now accepts", reader$inputs[i])
    } else if (!identical(actual, expected)) {
      note("reader result changed", reader$inputs[i])
    }
  }
}

# validate() must agree with the parser, except for \u0000, which is valid
# JSON that R strings cannot hold.
for (i in seq_along(reader$inputs)) {
  s <- reader$inputs[i]
  parses <- !failed(reader$results[[2]][[i]])
  if (!isTRUE(as.logical(validate(s)) == parses) && !grepl("\\u0000", s, fixed = TRUE)) note("validate() disagrees with fromJSON()", s)
}

# NDJSON
ndjson <- fixture$ndjson
for (j in seq_along(ndjson$flags)) {
  f <- ndjson$flags[[j]]
  for (i in seq_along(ndjson$inputs)) {
    actual <- try1(stream_in(textConnection(ndjson$inputs[[i]]), simplifyVector = f[1], simplifyDataFrame = f[2], simplifyMatrix = f[3]))
    if (!identical(actual, ndjson$results[[j]][[i]])) note("stream_in() result changed", ndjson$inputs[[i]])
  }
}

# Writer: every object with every set of options must give the same text.
writer <- fixture$writer
for (j in seq_along(writer$options)) {
  for (i in seq_along(writer$objects)) {
    expected <- writer$results[[j]][[i]]
    actual <- try1(as.character(do.call(toJSON, c(list(writer$objects[[i]]), writer$options[[j]]))))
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
