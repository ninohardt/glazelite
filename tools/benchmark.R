# Run from the package root against an installed build.
# Rscript tools/benchmark.R [iterations] [glazelite,jsonlite,yyjsonr]
# Point R_LIBS at a separate installation to compare package revisions.
args <- commandArgs(trailingOnly = TRUE)
iterations <- if (length(args)) as.integer(args[1L]) else 5L
stopifnot(is.finite(iterations), iterations > 0L)
packages <- c("glazelite", "jsonlite", "yyjsonr")
if (length(args) > 1L) {
  packages <- strsplit(args[2L], ",", fixed = TRUE)[[1L]]
} else {
  packages <- packages[vapply(packages, requireNamespace, logical(1), quietly = TRUE)]
}
stopifnot(all(packages %in% c("glazelite", "jsonlite", "yyjsonr")),
          glazelite::glazelite_available())
cat(R.version.string, R.version$platform, "\n")
for (pkg in packages) cat(pkg, as.character(packageVersion(pkg)), "\n")
cat("Median milliseconds over", iterations, "runs after one warm-up\n")

set.seed(42)
values <- rnorm(1e6)
mat <- matrix(values, 1000L)
rows <- data.frame(id = seq_len(2e5), x = rnorm(2e5), y = runif(2e5),
                   group = sample(letters, 2e5, TRUE),
                   active = sample(c(TRUE, FALSE), 2e5, TRUE),
                   count = sample.int(1000L, 2e5, TRUE))
records <- lapply(seq_len(2e4), function(i) {
  list(id = i, name = paste0("row", i), point = list(x = values[i], y = values[i + 1L]),
       tags = c("red", "blue"))
})
inputs <- list(doubles = values, matrix = mat, frame = rows, nested = records)
docs <- lapply(inputs[c("doubles", "frame", "nested")], function(x) {
  as.character(glazelite::toJSON(x, auto_unbox = TRUE))
})
writers <- list(
  glazelite = function(x) glazelite::toJSON(x, auto_unbox = TRUE),
  jsonlite = function(x) jsonlite::toJSON(x, auto_unbox = TRUE, digits = NA),
  yyjsonr = function(x) yyjsonr::write_json_str(x, opts = list(auto_unbox = TRUE))
)
readers <- list(
  glazelite = function(x) glazelite::fromJSON(x),
  jsonlite = function(x) jsonlite::fromJSON(x),
  yyjsonr = function(x) yyjsonr::read_json_str(x)
)

measure <- function(fn, x) {
  invisible(fn(x))
  elapsed <- numeric(iterations)
  for (i in seq_len(iterations)) {
    gc()
    start <- as.numeric(Sys.time())
    invisible(fn(x))
    elapsed[i] <- as.numeric(Sys.time()) - start
  }
  median(elapsed) * 1000
}
results <- vapply(packages, function(pkg) {
  c(setNames(vapply(inputs, function(x) measure(writers[[pkg]], x), numeric(1)),
             paste("write", names(inputs))),
    setNames(vapply(docs, function(x) measure(readers[[pkg]], x), numeric(1)),
             paste("read", names(docs))))
}, numeric(7))
print(round(results, 1))

# Measure R allocations for a two-row frame with a short first record.
# This excludes memory allocated directly by C++.
if (capabilities("profmem")) local({
  path <- tempfile()
  on.exit(unlink(path))
  fields <- sprintf('"k%d":"v"', 1:2000)
  doc <- paste0("[{},{", paste(fields, collapse = ","), "}]")
  Rprofmem(path)
  wide <- tryCatch(glazelite::fromJSON(doc), finally = Rprofmem(NULL))
  stopifnot(identical(dim(wide), c(2L, 2000L)))
  allocations <- grep("^[0-9]+ ", readLines(path), value = TRUE)
  total <- sum(as.numeric(sub(" .*", "", allocations)))
  cat(sprintf("Wide frame (%d bytes), R allocations %.3f MiB\n",
              nchar(doc, type = "bytes"), total / 2^20))
  if (total > 16 * 2^20) warning("Check speculative allocation for late columns")
})
