# Compares what two builds of glazelite return, over the reader and writer
# fixtures of tests/fixtures/v0.1.2.rds (each reader input with four sets of
# simplify flags, each writer object with each option set), extra shapes
# with 18 option sets, and round trips. Each result is deparsed, or is the
# error message.
#
# Run from the package root; point R_LIBS at the library of each build:
#
#   R_LIBS=<library of build A> Rscript tools/compare-versions.R collect a.rds
#   R_LIBS=<library of build B> Rscript tools/compare-versions.R collect b.rds
#   Rscript tools/compare-versions.R diff a.rds b.rds [all]
#
# To compare with the CRAN release, install it into its own library first:
#   Rscript -e 'install.packages("glazelite", lib = "<dir>")'
# diff prints the differences grouped by the text that changed, with one
# example each; with "all" it prints every one. The options are those that
# 0.3.0 already knows, so that older builds can be compared too.
args <- commandArgs(trailingOnly = TRUE)
stopifnot(length(args) >= 2L, args[1L] %in% c("collect", "diff"))
fixtures <- normalizePath(file.path("tests", "fixtures", "v0.1.2.rds"), mustWork = TRUE)

if (args[1L] == "collect") {
  library(glazelite)
  out_file <- file.path(normalizePath(dirname(args[2L])), basename(args[2L]))
  f <- readRDS(fixtures)
  old <- setwd(tempdir())  # fromJSON() would read a file named like an input
  on.exit(setwd(old))
  cap <- function(expr) {
    tryCatch(paste(deparse(withCallingHandlers(expr, warning = function(w)
               invokeRestart("muffleWarning"))), collapse = ""),
             error = function(e) paste("ERROR:", conditionMessage(e)))
  }
  out <- list()
  fl <- f$reader$flags
  for (i in seq_along(f$reader$inputs)) for (j in seq_along(fl)) {
    a <- fl[[j]]
    out[[sprintf("R|%d|%d", i, j)]] <- cap(fromJSON(f$reader$inputs[i], simplifyVector = a[1],
                                                    simplifyDataFrame = a[2], simplifyMatrix = a[3]))
  }
  for (i in seq_along(f$writer$objects)) for (j in seq_along(f$writer$options)) {
    out[[sprintf("W|%d|%d", i, j)]] <- cap(as.character(do.call(toJSON,
      c(list(f$writer$objects[[i]]), f$writer$options[[j]]))))
  }
  t2 <- as.POSIXct(c("2026-01-02 03:04:05", NA), tz = "UTC")
  extra <- list(
    nest = list(a = list(b = list(c = 1:3, d = "x")), e = list(list(f = TRUE), list(f = NA))),
    dup = list(a = 1, a = 2), partial = list(a = 1, 2),
    emptyname = setNames(list(1, 2), c("", "b")),
    rownm = data.frame(x = 1:2, row.names = c("p", "q")),
    rownum = data.frame(x = 1:2, row.names = c("10", "20")),
    listcol = data.frame(id = 1:2, l = I(list(1:2, NULL))),
    dfcol = local({ d <- data.frame(id = 1:2); d$s <- data.frame(a = 3:4); d }),
    na = data.frame(x = c(NA, 1.5), s = c("a", NA)), times = t2, lt = as.POSIXlt(t2),
    dates = as.Date(c("2026-01-01", NA)), fac = factor(c("a", NA)),
    mat = matrix(c(1.5, NA, 3, 4), 2), arr3 = array(1:8, c(2, 2, 2)), named = c(a = 1, b = 2),
    big = c(2^53, -2^31, 1e300, 5e-324),
    utf = c("é", "☃", "\U0001F600", "a\"b\\c\n\t\001"),
    emptydf = data.frame(), zero = numeric(), nul = NULL,
    nested_df = list(a = data.frame(x = 1), b = list(data.frame(y = "z"))),
    unbox = list(a = unbox(1), b = unbox("x")), asis = list(a = I(1)),
    json = structure('{"k":1}', class = "json"))
  opts <- list(list(), list(auto_unbox = TRUE), list(pretty = TRUE), list(dataframe = "columns"),
               list(dataframe = "values"), list(na = "null"), list(na = "string"),
               list(null = "null"), list(digits = 4), list(digits = I(6)),
               list(POSIXt = "ISO8601"), list(POSIXt = "epoch"), list(Date = "epoch"),
               list(factor = "integer"), list(rownames = TRUE), list(rownames = FALSE),
               list(always_decimal = TRUE), list(UTC = TRUE))
  for (on in names(extra)) for (j in seq_along(opts))
    out[[sprintf("X|%s|%d", on, j)]] <- cap(as.character(do.call(toJSON, c(list(extra[[on]]), opts[[j]]))))
  for (on in names(extra))
    out[[sprintf("RT|%s", on)]] <- cap(fromJSON(as.character(toJSON(extra[[on]], auto_unbox = TRUE))))
  saveRDS(list(version = format(packageVersion("glazelite")), out = out, opts = opts), out_file)
  cat("glazelite", format(packageVersion("glazelite")), ":", length(out), "cases written to",
      out_file, "\n")
  quit(save = "no")
}

stopifnot(length(args) >= 3L)
a <- readRDS(args[2L])
b <- readRDS(args[3L])
show_all <- length(args) > 3L && args[4L] == "all"
f <- readRDS(fixtures)
o <- a$opts
keys <- intersect(names(a$out), names(b$out))
same <- vapply(keys, function(k) identical(a$out[[k]], b$out[[k]]), TRUE)
d <- keys[!same]
cat(sprintf("%s (%s) against %s (%s): %d cases, %d differences\n", args[2L], a$version,
            args[3L], b$version, length(keys), length(d)))
if (!length(d)) quit(save = "no")
print(table(kind = c(R = "reader", W = "writer", X = "extra", RT = "round trip")[sub("\\|.*", "", d)]))
first_diff <- function(x, y) {
  n <- min(nchar(x), nchar(y))
  cx <- strsplit(substr(x, 1, n), "")[[1]]
  cy <- strsplit(substr(y, 1, n), "")[[1]]
  at <- which(cx != cy)[1]
  if (is.na(at)) n + 1L else at
}
describe <- function(k) {
  p <- strsplit(k, "|", fixed = TRUE)[[1]]
  switch(p[1],
    R = paste("fromJSON", substr(encodeString(f$reader$inputs[as.integer(p[2])]), 1, 120),
              "with flags", p[3]),
    W = paste("fixture object", p[2], "with",
              paste(deparse(f$writer$options[[as.integer(p[3])]]), collapse = "")),
    X = paste(p[2], "with", paste(deparse(o[[as.integer(p[3])]]), collapse = "")),
    RT = paste("round trip of", p[2]))
}
show_one <- function(k) {
  x <- a$out[[k]]; y <- b$out[[k]]
  at <- first_diff(x, y)
  from <- max(1L, at - 60L)
  cat("\n*", describe(k), sprintf("(first difference at character %d)", at),
      "\n   A:", substr(x, from, from + 200L), "\n   B:", substr(y, from, from + 200L), "\n")
}
if (show_all) {
  for (k in d) show_one(k)
  quit(save = "no")
}
group <- vapply(d, function(k) {
  x <- a$out[[k]]; y <- b$out[[k]]
  at <- first_diff(x, y)
  paste(substr(x, max(1, at - 25), at + 30), " => ", substr(y, max(1, at - 25), at + 30))
}, "")
tb <- sort(table(group), decreasing = TRUE)
cat("\n", length(tb), "groups, by the text around the first difference (A => B):\n")
for (g in names(tb)) {
  cat(sprintf("\n%d x  %s", tb[[g]], g))
  show_one(d[group == g][1])
}
