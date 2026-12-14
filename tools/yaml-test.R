# Runs readYAML() over the public YAML test suite and compares every result
# with the suite's expectation.
#
#   Rscript tools/yaml-test.R <path to the suite's data>
#
# <path to the suite's data> is a checkout of a data release of
# https://github.com/yaml/yaml-test-suite (a tag such as data-2022-01-17):
# one directory for each test with the document in 'in.yaml', the same data
# in 'in.json' where JSON can hold it, and a file 'error' when the document
# is not valid. The script tests the installed glazelite; point R_LIBS at a
# separate library to test a particular build. It is run by hand: the suite
# is not part of the package, and tools/ is left out of the source package.
#
# What is expected:
#   * A document that is not valid is an error.
#   * A valid document gives the values of 'in.json', read with
#     simplifyVector = FALSE so that every value can be compared on its own,
#     and is also readable with the default arguments. A number may be a
#     double where the JSON file has an integer (450.00 against 450).
#   * A stream of several documents is an error that says so: fromYAML()
#     reads one document.
#   * A stream without a document gives NULL.
# A valid test without 'in.json' has keys that are not strings, or tags that
# JSON cannot express. It has no expectation here; the script reports how
# many of them are read.
args <- commandArgs(trailingOnly = TRUE)
if (!length(args)) stop("usage: Rscript tools/yaml-test.R <path to the suite's data>")
suite <- args[1L]
stopifnot(dir.exists(suite), requireNamespace("glazelite", quietly = TRUE),
          glazelite::glazelite_available())
library(glazelite)
files <- sort(list.files(suite, pattern = "^in\\.yaml$", recursive = TRUE))
stopifnot(length(files) > 0L)
cat("glazelite", as.character(packageVersion("glazelite")), "from", find.package("glazelite"),
    "\nyaml-test-suite,", length(files), "tests\n")

# The first difference between the expectation and the result, or "".
differ <- function(want, got, at = "$") {
  if (is.null(want)) return(if (is.null(got)) "" else sprintf("%s: expected null", at))
  if (is.list(want)) {
    if (!is.list(got) || inherits(got, "data.frame")) return(sprintf("%s: expected a container", at))
    if (length(want) != length(got)) return(sprintf("%s: %d members, got %d", at, length(want), length(got)))
    if (is.null(names(want))) {
      if (length(got) && !is.null(names(got))) return(sprintf("%s: expected a sequence", at))
      for (i in seq_along(want)) {
        d <- differ(want[[i]], got[[i]], sprintf("%s[%d]", at, i))
        if (nzchar(d)) return(d)
      }
      return("")
    }
    # The order of the keys in 'in.json' is not always that of the document.
    if (!setequal(names(want), names(got))) return(sprintf("%s: keys differ", at))
    for (i in seq_along(want)) {
      # By position, because `[[` does not find the empty name.
      key <- names(want)[i]
      d <- differ(want[[i]], got[[match(key, names(got))]], paste0(at, ".", key))
      if (nzchar(d)) return(d)
    }
    return("")
  }
  same <- if (is.character(want)) {
    is.character(got) && identical(enc2utf8(got), enc2utf8(want))
  } else if (is.logical(want)) {
    identical(got, want)
  } else {
    is.numeric(got) && length(got) == 1L && isTRUE(got == want)
  }
  if (same) "" else sprintf("%s: expected %s, got %s", at, paste(deparse(want), collapse = ""),
                            paste(deparse(got), collapse = ""))
}

results <- lapply(files, function(file) {
  path <- file.path(suite, file)
  dir <- dirname(path)
  json <- file.path(dir, "in.json")
  invalid <- file.exists(file.path(dir, "error"))
  warned <- FALSE
  got <- withCallingHandlers(
    tryCatch(readYAML(path, simplifyVector = FALSE), error = function(e) e),
    warning = function(w) {
      warned <<- TRUE
      invokeRestart("muffleWarning")
    })
  failed <- inherits(got, "error")
  several <- failed && grepl("documents, and one is read", conditionMessage(got), fixed = TRUE)
  kind <- "valid"
  verdict <- if (invalid) {
    kind <- "invalid"
    if (failed) "pass" else "accepted"
  } else if (!file.exists(json)) {
    kind <- "valid, no JSON form"
    if (several) "several documents" else if (failed) paste("rejected:", conditionMessage(got)) else "read"
  } else {
    text <- readChar(json, file.size(json), useBytes = TRUE)
    want <- tryCatch(fromJSON(text, simplifyVector = FALSE), error = function(e) e)
    if (!length(text) || !grepl("[^[:space:]]", text)) {
      kind <- "valid, no document"
      if (failed) paste("rejected:", conditionMessage(got)) else if (is.null(got)) "pass" else "not NULL"
    } else if (inherits(want, "error")) {
      # Several JSON values in the file: a stream of documents.
      kind <- "valid, several documents"
      if (several) "pass" else if (failed) paste("rejected:", conditionMessage(got)) else "read as one document"
    } else if (failed) {
      paste("rejected:", conditionMessage(got))
    } else {
      d <- tryCatch(differ(want, got), error = function(e) paste("comparison failed:", conditionMessage(e)))
      if (nzchar(d)) {
        paste("wrong value:", d)
      } else {
        # The same document with the default arguments, and as text.
        simplified <- suppressWarnings(tryCatch(readYAML(path), error = function(e) e))
        yaml <- readChar(path, file.size(path), useBytes = TRUE)
        Encoding(yaml) <- "UTF-8"
        as_text <- suppressWarnings(tryCatch(fromYAML(yaml, simplifyVector = FALSE), error = function(e) e))
        if (inherits(simplified, "error")) {
          paste("error with the default arguments:", conditionMessage(simplified))
        } else if (!identical(as_text, got)) {
          "fromYAML() of the text differs from readYAML() of the file"
        } else "pass"
      }
    }
  }
  list(name = dirname(file), kind = kind, verdict = verdict, warned = warned)
})

kind <- vapply(results, `[[`, "", "kind")
verdict <- vapply(results, `[[`, "", "verdict")
count <- function(k) sprintf("%d of %d", sum(verdict[kind == k] == "pass"), sum(kind == k))
cat("invalid, rejected:                         ", count("invalid"), "\n")
cat("valid, read as expected:                   ", count("valid"), "\n")
cat("valid, several documents, error says so:   ", count("valid, several documents"), "\n")
cat("valid, no document, NULL:                  ", count("valid, no document"), "\n")
free <- kind == "valid, no JSON form"
cat(sprintf("valid, no JSON form (no expectation):       %d read, %d several documents, %d rejected\n",
            sum(verdict[free] == "read"), sum(verdict[free] == "several documents"),
            sum(startsWith(verdict[free], "rejected"))))
cat("tests that gave the warning for a repeated key:", sum(vapply(results, `[[`, NA, "warned")), "\n")
failed <- which(!free & verdict != "pass")
if (length(failed)) {
  cat("Not passing:\n")
  for (i in failed) cat(sprintf("  %s | %s | %s\n", results[[i]]$name, kind[i], substr(verdict[i], 1L, 150L)))
}
rejected <- which(free & startsWith(verdict, "rejected"))
if (length(rejected)) {
  cat("Valid tests without a JSON form that are rejected:\n")
  for (i in rejected) cat(sprintf("  %s | %s\n", results[[i]]$name, substr(verdict[i], 1L, 150L)))
}
if (length(failed)) quit(status = 1L)
