# Writes and reads JSON files above 2 GiB and checks that every value comes
# back unchanged.
#
# Run it by hand before a release, on each platform that can be reached:
#
#   Rscript tools/large-files.R [size in GiB] [directory for the files]
#
# The size defaults to 2.1 GiB, just above the 2^31 bytes at which 0.2.0
# failed to read on Windows. A size above 4 also crosses 2^32 bytes. The
# directory defaults to tempdir(). The script tests the installed glazelite;
# point R_LIBS at a separate library to test a particular build.
#
# This is not part of R CMD check and never runs on CRAN: the directory
# tools/ is left out of the source package. For the default size it needs
# about 3 GB of disk, 5 GB of memory and one to two minutes, most of them for
# creating the values and comparing them; all three grow with the size.
args <- commandArgs(trailingOnly = TRUE)
gib <- if (length(args)) as.numeric(args[1L]) else 2.1
dir <- if (length(args) > 1L) args[2L] else tempdir()
stopifnot(is.finite(gib), gib > 0, dir.exists(dir),
          requireNamespace("glazelite", quietly = TRUE),
          glazelite::glazelite_available())
library(glazelite)
target <- gib * 2^30
cat(R.version.string, R.version$platform, "\n")
cat("glazelite", as.character(packageVersion("glazelite")), "from",
    find.package("glazelite"), "\n")
cat(sprintf("Target size %.2f GiB (%.0f bytes), files in %s\n", gib, target, dir))

timed <- function(label, expr) {
  elapsed <- system.time(value <- expr)[["elapsed"]]
  cat(sprintf("  %-34s %6.1f s\n", label, elapsed))
  invisible(value)
}
check <- function(ok, what) {
  if (!isTRUE(ok)) stop("FAILED: ", what, call. = FALSE)
}
size_line <- function(path) {
  size <- file.size(path)
  cat(sprintf("  file size %.0f bytes (%.2f GiB)\n", size, size / 2^30))
  check(size > target, "the file is smaller than the target size")
  if (gib >= 2) check(size > .Machine$integer.max, "the file is not above 2^31 - 1 bytes")
}

# The values differ from column to column and from row to row, so that a
# piece of the file that is lost, repeated or moved cannot go unnoticed.
set.seed(20261214)
base <- runif(1e6)
column <- function(i) base + i

## ---- one JSON document ------------------------------------------------------
cat("One JSON document\n")
local({
  path <- file.path(dir, "glazelite-large-document.json")
  on.exit(unlink(path))
  n <- ceiling(target / 17.5e6)          # one column is about 18 MB of text
  data <- lapply(seq_len(n), column)
  names(data) <- paste0("x", seq_len(n))
  timed(sprintf("write_json(), %d columns", n), write_json(data, path))
  rm(data)
  invisible(gc())
  size_line(path)
  same <- function(result) {
    identical(names(result), paste0("x", seq_len(n))) &&
      all(vapply(seq_len(n), function(i) identical(result[[i]], column(i)), logical(1)))
  }
  result <- timed("read_json()", read_json(path, simplifyVector = TRUE))
  check(same(result), "read_json() did not return the values that were written")
  rm(result)
  invisible(gc())
  result <- timed("fromJSON() with the file path", fromJSON(path))
  check(same(result), "fromJSON() did not return the values that were written")
})
invisible(gc())

## ---- newline-delimited JSON -------------------------------------------------
cat("Newline-delimited JSON\n")
local({
  path <- file.path(dir, "glazelite-large-records.ndjson")
  on.exit(unlink(path))
  pool <- vapply(1:1000, function(k) {
    paste(rep(sprintf("%04d", k), 20), collapse = "-")
  }, character(1))
  rows <- ceiling(target / 120)          # one record is about 145 bytes
  records <- data.frame(id = seq_len(rows),
                        x = base[(seq_len(rows) - 1L) %% length(base) + 1L] + seq_len(rows),
                        s = pool[seq_len(rows) %% length(pool) + 1L])
  timed(sprintf("stream_out(), %d records", rows), stream_out(records, path))
  size_line(path)
  result <- timed("stream_in() of the file path", stream_in(path))
  check(is.data.frame(result) && nrow(result) == rows,
        "stream_in() returned a different number of records")
  check(identical(result$id, records$id) && identical(result$x, records$x) &&
          identical(result$s, records$s),
        "stream_in() did not return the values that were written")
  rm(result)
  invisible(gc())
  seen <- 0
  total <- 0
  last <- 0L
  timed("stream_in() with a handler", stream_in(path, handler = function(page) {
    seen <<- seen + nrow(page)
    total <<- total + sum(page$x)
    last <<- page$id[nrow(page)]
  }, pagesize = 100000L))
  check(seen == rows && last == rows, "the handler saw a different number of records")
  check(isTRUE(all.equal(total, sum(records$x))), "the handler saw different values")
})

cat("All large-file checks passed\n")
