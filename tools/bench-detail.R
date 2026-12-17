# Times small calls and nested shapes, where per-call and per-object costs
# show, which tools/benchmark.R (large inputs) does not. Each value is the
# median over 15 batches of repeated calls, in microseconds.
#
# Run from anywhere; point R_LIBS at the library of the build to time:
#
#   R_LIBS=<library> Rscript tools/bench-detail.R a.rds
#   Rscript tools/bench-detail.R compare a.rds b.rds [more.rds ...]
#
# Run each build at least twice, alternating, and compare the runs of one
# build with each other first: differences under a few percent are noise.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) && args[1L] == "compare") {
  files <- args[-1L]
  stopifnot(length(files) >= 2L)
  res <- lapply(files, readRDS)
  tab <- as.data.frame(lapply(res, function(r) signif(r$times, 3)))
  names(tab) <- vapply(seq_along(res), function(i)
    paste0(basename(files[i]), " (", res[[i]]$version, ")"), "")
  last <- res[[length(res)]]$times
  tab[["last vs first, %"]] <- round((last / res[[1L]]$times - 1) * 100)
  print(tab)
  quit(save = "no")
}
stopifnot(length(args) == 1L)
library(glazelite)
set.seed(1)
n <- 2e4
tm <- function(f, reps) {
  f()
  r <- replicate(15, {
    t0 <- proc.time()[["elapsed"]]
    for (i in seq_len(reps)) f()
    proc.time()[["elapsed"]] - t0
  })
  median(r) / reps * 1e6
}
tiny_list <- list(a = 1, b = "x", c = TRUE)
records <- lapply(1:n, function(i) list(id = i, name = paste0("n", i), score = runif(1),
                                         tags = c("a", "b"), sub = list(x = i, y = "z")))
named_in_named <- lapply(setNames(1:n, paste0("k", 1:n)), function(i) list(a = i, b = i + 0.5, c = "s"))
inner_only <- lapply(1:n, function(i) list(a = i, b = i + 0.5, c = "s"))
chr_in_list <- lapply(1:n, function(i) c("alpha", "beta", "gamma"))
named_scalars <- lapply(1:n, function(i) list(a = i))
ints_in_list <- lapply(1:n, function(i) i)
outer_big <- as.list(setNames(1:2e5, paste0("k", 1:2e5)))
dfcol <- data.frame(id = 1:n)
dfcol$s <- data.frame(a = 1:n, b = "q")
records_text <- as.character(toJSON(records, auto_unbox = TRUE))
# 10,000 rows in pages of 500: 0.3.0 formatted all rows for every page.
stamps <- data.frame(t = as.POSIXct("2020-01-01", tz = "UTC") + 1:1e4,
                     f = factor(sample(letters, 1e4, TRUE)))
stream_file <- tempfile()
times <- c(
  tiny_list = tm(function() toJSON(tiny_list, auto_unbox = TRUE), 4000),
  tiny_vector = tm(function() toJSON(1:3), 4000),
  tiny_read = tm(function() fromJSON('{"a":1,"b":[1,2]}'), 4000),
  records_write = tm(function() toJSON(records, auto_unbox = TRUE), 20),
  records_read = tm(function() fromJSON(records_text), 30),
  named_in_named = tm(function() toJSON(named_in_named, auto_unbox = TRUE), 40),
  inner_objects = tm(function() toJSON(inner_only, auto_unbox = TRUE), 40),
  chr_in_list = tm(function() toJSON(chr_in_list), 60),
  named_scalars = tm(function() toJSON(named_scalars, auto_unbox = TRUE), 60),
  ints_in_list = tm(function() toJSON(ints_in_list, auto_unbox = TRUE), 200),
  object_200k_keys = tm(function() toJSON(outer_big, auto_unbox = TRUE), 10),
  df_column_write = tm(function() toJSON(dfcol), 40),
  stream_out_dates = tm(function() stream_out(stamps, file(stream_file), verbose = FALSE), 2))
unlink(stream_file)
saveRDS(list(version = format(packageVersion("glazelite")), R = R.version.string,
             times = times), args[1L])
print(signif(times, 3))
