# Runs the examples from jsonlite's GitHub issues that glazelite's choices
# rest on, and prints what glazelite and jsonlite give for each. The numbers
# are issues and pull requests at https://github.com/jeroen/jsonlite.
#
#   Rscript tools/jsonlite-issues.R
#
# Needs jsonlite. Point R_LIBS at a library to test a particular build of
# glazelite. The output is for reading, not checked: where glazelite differs
# on purpose, NEWS.md and the README say so.
stopifnot(requireNamespace("glazelite"), requireNamespace("jsonlite"))
cat("glazelite", format(packageVersion("glazelite")), "- jsonlite",
    format(packageVersion("jsonlite")), "-", R.version.string, "\n")
G <- asNamespace("glazelite")
J <- asNamespace("jsonlite")
# S4 classes for the serializeJSON() cases, defined here because a namespace
# is locked.
setClass("Complexo", contains = "list")
setClass("dc2", contains = "list", validity = function(object) !is.null(object$name))

show <- function(id, expr) {
  e <- substitute(expr)
  run <- function(ns) {
    r <- tryCatch(withCallingHandlers(eval(e, new.env(parent = ns)), warning = function(w) {
      cat("    [warning]", conditionMessage(w), "\n")
      invokeRestart("muffleWarning")
    }), error = function(err) paste("ERROR:", conditionMessage(err)))
    paste(utils::capture.output(str(unclass(r), give.attr = TRUE, vec.len = 6, nchar.max = 300)),
          collapse = "\n             ")
  }
  cat(sprintf("\n## %s  %s\n  glazelite: %s\n  jsonlite : %s\n", id, deparse1(e), run(G), run(J)))
}

cat("\n# Numbers\n")
show("#443", toJSON(c(2e-7, 2e-6, 2e-5, 2e-4, 2e-3)))
show("#443", toJSON((1:9) * 1e-5))
show("#363", toJSON(c(1e-5, 0.0001, 123456789012)))
show("#363", toJSON(0.0001, digits = 3))
show("#301", toJSON(c(9.865, 1.865, 0.125), digits = 2))
show("#460", toJSON(data.frame(x = pi)))
show("#435", toJSON(c(-0, 0L), digits = 4))
show("#412", identical(fromJSON(toJSON(pi, digits = I(17))), pi))
show("#455", fromJSON(toJSON(as.double(1:3), always_decimal = TRUE)))
show("#399", toJSON(list(x = 0 + 0i), digits = NA))
show("#399", toJSON(c(1e10 + 1e-5i), digits = NA))
show("#94", toJSON(c(Inf, -Inf, NA, NaN)))
show("#254", toJSON(data.frame(x = c(NA, 1)), na = "NA"))

cat("\n# Strings that look like missing values\n")
show("#402", fromJSON('["NA"]'))
show("#314", fromJSON('{"iso2c":["NA","NA"]}'))
show("#245", fromJSON('[{"d":"Inf"}]'))

cat("\n# Classes and force = TRUE\n")
show("#479", toJSON(structure(1L, class = "foo"), force = TRUE))
show("#479", toJSON(summary(c("a", "b", "a")), force = TRUE))
show("#479", toJSON(list(n = structure(3L, class = "foo")), force = TRUE))
show("#424", toJSON(structure(1:3, class = c("haven_labelled", "vctrs_vctr", "integer"))))
show("#407", toJSON(structure(493L, class = "octmode")))
show("#193", toJSON(as.difftime(c(1.5, 3), units = "mins")))
show("#369", toJSON(as.environment(list(a = "a"))))
show("#432", { e <- new.env(); class(e) <- c("Klass", "R6"); try(toJSON(e), silent = TRUE); class(e) })
show("#141", { x <- unbox(1); x[2] <- 3; toJSON(list(a = x)) })

cat("\n# Names and keys\n")
show("#410", toJSON(list(a = 1, 5, 6)))
show("#200", toJSON(list("a", b = "b")))
show("#200", names(fromJSON('{"":["a"],"b":["b"]}')))
show("#380/#383", toJSON(setNames(list(1), iconv("caf\xe9", "latin1", "latin1"))))

cat("\n# Data frames\n")
show("#411", toJSON(data.frame(a = integer(), b = character())))
show("#397", toJSON(list(x = 1, y = data.frame(a = 2, b = 3)), auto_unbox = TRUE))
show("#376", toJSON(data.frame(foo = c(NA, TRUE), l = I(list(1:2, NA)))))
show("#143", toJSON(fromJSON('[{"name":"anna","props":{"female":true}},{"name":"jerry"}]')))
show("#436", fromJSON('{"id": "x", "owner": {"id": 251, "name": "t"}}'))
show("#325", rbind_pages(list(
  a = local({ d <- data.frame(id = 1:2); d$v <- data.frame(f = c("x", "y")); d }),
  b = local({ d <- data.frame(id = 3L); d$v <- data.frame(f = "z"); d }))))

cat("\n# Dates and MongoDB\n")
show("#177", toJSON(as.POSIXlt("2017-04-13 19:13:19", tz = "UTC")))
show("#391", toJSON(unbox(as.POSIXlt("2018-08-16 19:12:19", tz = "UTC"))))
show("#194", toJSON(list(t = as.POSIXct("2017-07-31", tz = "UTC")), POSIXt = "mongo", auto_unbox = TRUE))
show("#192", toJSON(list(TS = list("$gte" = as.POSIXct("2015-01-01", tz = "UTC"))),
                    auto_unbox = TRUE, POSIXt = "mongo"))
show("#192", fromJSON('{"a": {"$date": 1549446556000}}'))
show("#247", toJSON(as.raw(c(255, 255)), raw = "mongo"))

cat("\n# Input, streams and serialization\n")
show("#211", fromJSON(NA_character_))
show("#211", fromJSON(NA))
show("#70", fromJSON('{"m":null}'))
show("#190", prettify("[1,2]"))
show("#138", is.null(stream_out(cars[1:2, ], con = file(tempfile()), verbose = FALSE)))
show("#116", stream_in(textConnection('["Gilbert", "2013", 24, true]\n["Alexa", "2013", 29, true]'),
                       verbose = FALSE))
show("#414", { f <- tempfile(fileext = ".json.gz"); con <- gzfile(f, "w")
               writeLines('{"a":1}', con); close(con); fromJSON(f) })
show("#404", unserializeJSON("[1,2,3,4]"))
show("#400", serializeJSON(1:2, pretty = TRUE))
show("#362", unserializeJSON(serializeJSON(new("Complexo"))))
show("#365", unserializeJSON(serializeJSON(new("dc2", list(name = "1")))))

cat("\n# Deep nesting (PR #473/#474)\n")
for (n in c(600L, 1000L, 1001L, 20000L)) {
  txt <- paste0(strrep("[", n), strrep("]", n))
  deep <- list()
  for (i in seq_len(n - 1L)) deep <- list(deep)
  for (pkg in c("glazelite", "jsonlite")) {
    ns <- asNamespace(pkg)
    tr <- function(e) tryCatch({ force(e); "ok" }, error = function(err) substr(conditionMessage(err), 1, 60))
    cat(sprintf("%-9s depth %5d  read: %-40s write: %s\n", pkg, n,
                tr(ns$fromJSON(txt, simplifyVector = FALSE)), tr(ns$toJSON(deep))))
  }
}

cat("\n# Decimal comma locale (#395, #317, PR #478)\n")
old <- Sys.getlocale("LC_NUMERIC")
set <- FALSE
for (loc in c("de_DE.UTF-8", "de_DE", "German_Germany.1252")) {
  if (nzchar(suppressWarnings(Sys.setlocale("LC_NUMERIC", loc)))) { set <- TRUE; break }
}
if (set) {
  cat("LC_NUMERIC:", Sys.getlocale("LC_NUMERIC"), "\n")
  show("#395", fromJSON("[77.87,3.5e2]"))
  show("#317", toJSON(list(x = 40.88), auto_unbox = TRUE, use_signif = TRUE))
  show("#317", toJSON(c(40.88, 1 / 3), digits = I(3)))
  invisible(suppressWarnings(Sys.setlocale("LC_NUMERIC", old)))
} else {
  cat("No German locale on this system; skipped.\n")
}
