# Runs fromTOML() over the public TOML test suite and compares every result
# with the suite's expectation.
#
#   Rscript tools/toml-test.R <path to toml-test> [TOML version, default 1.1.0]
#
# <path to toml-test> is a checkout of https://github.com/toml-lang/toml-test.
# The script tests the installed glazelite; point R_LIBS at a separate library
# to test a particular build. It is run by hand: the suite is not part of the
# package, and tools/ is left out of the source package.
#
# A valid document must give the expected values, read with
# simplifyVector = FALSE so that every value can be compared on its own, and
# must also be readable with the default arguments. An invalid document must
# be an error. Where R cannot hold what the suite expects, the script
# compares what glazelite documents instead and counts the test separately:
#   * an integer outside R's integer range is a double with the same value
#     (or the nearest double);
#   * a time of day alone is a string;
#   * a date with a time and no offset is a POSIXct counted as UTC;
#   * a document with the character U+0000 in a string is an error, because
#     R strings cannot hold it.
args <- commandArgs(trailingOnly = TRUE)
if (!length(args)) stop("usage: Rscript tools/toml-test.R <path to toml-test> [TOML version]")
tests <- file.path(args[1L], "tests")
version <- if (length(args) > 1L) args[2L] else "1.1.0"
listing <- file.path(tests, paste0("files-toml-", version))
stopifnot(file.exists(listing), requireNamespace("glazelite", quietly = TRUE),
          glazelite::glazelite_available())
library(glazelite)
cat("glazelite", as.character(packageVersion("glazelite")), "from", find.package("glazelite"),
    "\ntoml-test for TOML", version, "\n")

files <- grep("\\.toml$", readLines(listing, warn = FALSE), value = TRUE)
notes <- character()
note <- function(what) notes <<- union(notes, what)

is_leaf <- function(x) {
  is.list(x) && length(x) == 2L && setequal(names(x), c("type", "value")) &&
    is.character(x$type) && is.character(x$value)
}

# Seconds since midnight for "07:32", "07:32:00" or "07:32:00.5".
clock <- function(x) {
  part <- as.numeric(strsplit(x, ":", fixed = TRUE)[[1L]])
  sum(part * c(3600, 60, 1)[seq_along(part)])
}

# Seconds since 1970-01-01 for a date and time with or without an offset.
instant <- function(x) {
  m <- regmatches(x, regexec("^(\\d{4}-\\d{2}-\\d{2})[Tt ]([0-9:.]+)([Zz]|[+-]\\d{2}:\\d{2})?$", x))[[1L]]
  if (length(m) != 4L) return(NA_real_)
  offset <- if (m[4L] %in% c("", "Z", "z")) 0 else {
    (if (startsWith(m[4L], "-")) -1 else 1) * clock(substring(m[4L], 2L))
  }
  as.numeric(as.Date(m[2L])) * 86400 + clock(m[3L]) - offset
}

# The first difference between the expectation and the result, or "".
differ <- function(want, got, at = "$") {
  if (is_leaf(want)) {
    value <- want$value
    ok <- switch(want$type,
      string = is.character(got) && length(got) == 1L && identical(enc2utf8(got), enc2utf8(value)),
      bool = is.logical(got) && length(got) == 1L && identical(got, value == "true"),
      integer = if (is.integer(got) && length(got) == 1L) {
        identical(format(got, scientific = FALSE), sub("^\\+", "", value))
      } else if (is.double(got) && length(got) == 1L && abs(as.numeric(value)) > .Machine$integer.max) {
        note("integer outside R's integer range read as a double")
        got == as.numeric(value)
      } else FALSE,
      float = is.double(got) && length(got) == 1L && is.null(attributes(got)) &&
        (if (grepl("nan", value)) is.nan(got) else got == as.numeric(value)),
      # By value: format() writes the year 1 as "0001" on Windows and as "1"
      # on Linux.
      "date-local" = inherits(got, "Date") && length(got) == 1L &&
        identical(as.numeric(got), as.numeric(as.Date(value))),
      datetime = inherits(got, "POSIXct") && length(got) == 1L &&
        identical(attr(got, "tzone"), "UTC") && isTRUE(abs(as.numeric(got) - instant(value)) < 1e-6),
      "datetime-local" = {
        note("date with a time and no offset read as POSIXct in UTC")
        inherits(got, "POSIXct") && length(got) == 1L &&
          isTRUE(abs(as.numeric(got) - instant(value)) < 1e-6)
      },
      "time-local" = {
        note("time of day read as a string")
        is.character(got) && length(got) == 1L && isTRUE(abs(clock(got) - clock(value)) < 1e-9)
      },
      FALSE)
    if (isTRUE(ok)) return("")
    return(sprintf("%s: expected %s %s, got %s", at, want$type, value,
                   paste(deparse(got), collapse = "")))
  }
  if (!is.list(got) || inherits(got, "data.frame")) return(sprintf("%s: expected a container", at))
  if (!is.null(names(want)) || (!length(want) && !is.null(names(got)))) {
    if (!setequal(names(want), names(got)) || length(want) != length(got)) {
      return(sprintf("%s: keys differ", at))
    }
    for (i in seq_along(want)) {
      # By position, because `[[` does not find the empty name.
      key <- names(want)[i]
      d <- differ(want[[i]], got[[match(key, names(got))]], paste0(at, ".", key))
      if (nzchar(d)) return(d)
    }
    return("")
  }
  if (length(want) != length(got)) return(sprintf("%s: %d elements, got %d", at, length(want), length(got)))
  for (i in seq_along(want)) {
    d <- differ(want[[i]], got[[i]], sprintf("%s[%d]", at, i))
    if (nzchar(d)) return(d)
  }
  ""
}

results <- lapply(files, function(file) {
  path <- file.path(tests, file)
  name <- sub("\\.toml$", "", file)
  valid <- startsWith(file, "valid/")
  notes <<- character()
  got <- tryCatch(readTOML(path, simplifyVector = FALSE), error = function(e) e)
  verdict <- if (!valid) {
    if (inherits(got, "error")) "pass" else "accepted"
  } else if (inherits(got, "error") && grepl("U+0000", conditionMessage(got), fixed = TRUE)) {
    note("string with U+0000, which R cannot hold: error")
    "pass"
  } else if (inherits(got, "error")) {
    paste("rejected:", conditionMessage(got))
  } else {
    want <- read_json(sub("\\.toml$", ".json", path))
    d <- tryCatch(differ(want, got), error = function(e) paste("comparison failed:", conditionMessage(e)))
    if (nzchar(d)) {
      paste("wrong value:", d)
    } else {
      # The same document with the default arguments, and as text.
      simplified <- tryCatch(readTOML(path), error = function(e) e)
      text <- readChar(path, file.size(path), useBytes = TRUE)
      Encoding(text) <- "UTF-8"
      as_text <- tryCatch(fromTOML(text, simplifyVector = FALSE), error = function(e) e)
      if (inherits(simplified, "error")) {
        paste("error with the default arguments:", conditionMessage(simplified))
      } else if (!identical(as_text, got)) {
        "fromTOML() of the text differs from readTOML() of the file"
      } else "pass"
    }
  }
  list(name = name, valid = valid, verdict = verdict, notes = notes)
})

verdict <- vapply(results, `[[`, "", "verdict")
valid <- vapply(results, `[[`, NA, "valid")
cat(sprintf("valid:   %d of %d read as expected\n", sum(verdict[valid] == "pass"), sum(valid)))
cat(sprintf("invalid: %d of %d rejected\n", sum(verdict[!valid] == "pass"), sum(!valid)))
all_notes <- unlist(lapply(results[valid & verdict == "pass"], `[[`, "notes"))
if (length(all_notes)) {
  cat("Passing tests that were compared by glazelite's documented rules:\n")
  counts <- table(all_notes)
  cat(sprintf("  %3d  %s\n", as.integer(counts), names(counts)), sep = "")
}
failed <- which(verdict != "pass")
if (length(failed)) {
  cat("Not passing:\n")
  for (i in failed) cat(sprintf("  %s | %s\n", results[[i]]$name, substr(results[[i]]$verdict, 1L, 150L)))
}
if (length(failed)) quit(status = 1L)
