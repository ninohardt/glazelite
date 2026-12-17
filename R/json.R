#' Convert an R object to JSON text
#'
#' This function returns one R string, so it retains R's string-size limit.
#' Use [write_json()] for large output.
#'
#' The arguments and the output follow `jsonlite::toJSON()`, also for the
#' arguments that jsonlite takes from `...`. Two defaults differ: numbers
#' keep full precision unless `digits` is set, and when `na` is not given,
#' missing and non-finite numbers are written as `null` (jsonlite writes the
#' strings `"NA"`, `"NaN"`, `"Inf"` and `"-Inf"`). With `na` given, the
#' output is that of jsonlite with the same `na`. Names in `...` that are
#' not listed here are ignored, as in jsonlite.
#'
#' Where names repeat in a list or data frame, the keys are made unique as
#' jsonlite does, with [make.unique()] (`"a"`, `"a.1"`); an element without
#' a name is keyed by its position.
#' @param x An atomic vector, array, list, or data frame. Array dimensions are
#'   written in their existing order, including dimensions of length one or
#'   zero; the elements of a list matrix or array are written as values.
#'   As in jsonlite, dates, factors written as labels and date-times written
#'   as text are written as plain vectors even if they have dimensions. Data
#'   frames may contain matrix, array, list, and data-frame columns; a row of
#'   an array column is its slice. A time series (`ts`, `mts`) is written as its values or its matrix, as in
#'   jsonlite. A `bit64::integer64` vector is written as exact integers;
#'   [fromJSON()] reads integers beyond R's integer range as doubles, which
#'   hold them exactly only up to 2^53. Complex and raw vectors, functions,
#'   and `hms`, `blob`, `ITime` and other `vctrs` vectors are written as
#'   jsonlite writes them; see also `force`.
#' @param dataframe Data frame layout: rows, columns, or values.
#' @param matrix Write matrices and arrays row by row (`"rowmajor"`, the
#'   default) or column by column (`"columnmajor"`); this also applies to
#'   matrix columns of data frames written as columns.
#' @param Date Encode `Date` objects as ISO 8601 strings such as
#'   `"2026-01-31"` (`"ISO8601"`, the default) or as the number of days since
#'   1970-01-01 (`"epoch"`).
#' @param POSIXt Encode date-times as strings in the format R prints them
#'   (`"string"`, the default), as ISO 8601 strings (`"ISO8601"`), as
#'   milliseconds since 1970-01-01 UTC (`"epoch"`), or as MongoDB-style
#'   objects such as `{"$date": 1767323045000}` (`"mongo"`).
#' @param factor Encode factors as level labels (`"string"`, the default) or
#'   integer level indices (`"integer"`).
#' @param complex Encode complex numbers as strings such as `"1+2i"`
#'   (`"string"`, the default) or as an object of real and imaginary parts
#'   (`"list"`). The strings have as many significant digits as `digits`, or
#'   15 for the default, `digits = NA` (with which jsonlite fails).
#' @param raw Encode raw vectors as a base64 string (`"base64"`, the
#'   default), as hexadecimal strings (`"hex"`), as a MongoDB binary object
#'   (`"mongo"`), as integers (`"int"`), or as a JavaScript `Uint8Array`
#'   expression (`"js"`, which is not JSON). As in jsonlite, a raw column of
#'   a data frame written as rows or values is written as hexadecimal
#'   strings.
#' @param null Encode `NULL` as an empty object, `{}` (`"list"`, the
#'   default), or as JSON `null` (`"null"`).
#' @param na Encode missing values as JSON `null` (`"null"`) or as strings
#'   such as `"NA"` (`"string"`). When `na` is not given, missing and
#'   non-finite numbers are `null`, other missing values are as in jsonlite,
#'   and missing fields are left out of data frame rows.
#' @param auto_unbox Whether length-one atomic vectors become scalars. Use
#'   [unbox()] to mark individual values instead.
#' @param digits `NA` (the default) writes every number as the shortest text
#'   that reads back to the same value. A number gives the maximum number of
#'   decimal digits, and a number wrapped in [I()] the number of significant
#'   digits (at most 17); both round as jsonlite does.
#' @param pretty Whether to indent the output: `TRUE` for two spaces per
#'   level, or the number of spaces. Pretty file output ends with a newline.
#' @param force Write objects that jsonlite writes only with `force = TRUE`:
#'   an S4 object as the list of its slots, an environment as `{}`, and a
#'   vector of an unknown class as its data. Without it, these give an error.
#'   jsonlite writes an integer vector of an unknown class as `{}`, and
#'   glazelite writes its numbers.
#' @param ... Further options, as in jsonlite:
#'   * `always_decimal`: whether finite doubles keep a decimal point or
#'     exponent, which tells them from integers.
#'   * `UTC`: whether date-times are converted to UTC. With
#'     `POSIXt = "ISO8601"` the strings then end in `Z`.
#'   * `rownames`: whether row names of data frames are written, as a `_row`
#'     field. The default, `NULL`, writes character row names unless they
#'     are all digits, and not automatic ones. If a column is itself named
#'     `_row`, the row names are written in its place, as in jsonlite, and a
#'     warning is given; rename the column or set `rownames = FALSE` to keep
#'     it.
#'   * `keep_vec_names`: whether a named atomic vector is written as an
#'     object of scalars. As in jsonlite, a message says so.
#'   * `json_verbatim`: whether a string of class `json` is inserted as JSON
#'     text, unchecked, in place of a JSON string.
#'   * `use_signif`: whether `digits` counts significant digits; the default
#'     is `TRUE` for a number wrapped in [I()].
#'   * `time_format`: a [strftime()] format for date-times written as
#'     strings, in place of the default for `POSIXt`.
#'   * `fun`: write functions as their source lines (`"source"`, the
#'     default) or as a list (`"list"`).
#'   * `hms`: write `hms` times as strings (`"string"`, the default) or as
#'     seconds (`"secs"`).
#'   * `no_dots`: whether dots in keys are replaced by underscores.
#' @return A length-one character vector of class
#'   `c("glazelite_json", "json")`. It prints as plain JSON text; use
#'   [as.character()] to drop the class.
#' @seealso [fromJSON()] for the reverse conversion, [write_json()] to write
#'   to a file.
#' @examplesIf glazelite_available()
#' toJSON(c(1.5, NA, 3))
#' toJSON(c(1.5, NA, 3), na = "string")
#' toJSON(list(id = 1L, tags = c("a", "b")), auto_unbox = TRUE)
#' toJSON(matrix(1:6, nrow = 2))
#' toJSON(matrix(1:6, nrow = 2), matrix = "columnmajor")
#' toJSON(pi, digits = 3)
#' toJSON(c(a = 1, b = 2), keep_vec_names = TRUE)
#' toJSON(as.raw(c(1, 2, 255)))
#' toJSON(1+2i, digits = 3)
#'
#' df <- data.frame(id = 1:2, group = factor(c("a", "b")),
#'                  day = as.Date(c("2026-01-31", NA)))
#' toJSON(df)
#' toJSON(df, dataframe = "columns", factor = "integer", Date = "epoch")
#' toJSON(df, pretty = TRUE)
#' @export
toJSON <- function(x, dataframe = c("rows", "columns", "values"),
                   matrix = c("rowmajor", "columnmajor"),
                   Date = c("ISO8601", "epoch"),
                   POSIXt = c("string", "ISO8601", "epoch", "mongo"),
                   factor = c("string", "integer"),
                   complex = c("string", "list"),
                   raw = c("base64", "hex", "mongo", "int", "js"),
                   null = c("list", "null"), na = c("null", "string"),
                   auto_unbox = FALSE, digits = NA, pretty = FALSE,
                   force = FALSE, ...) {
  opts <- .writer_options(dataframe = dataframe, matrix = matrix, Date = Date,
                          POSIXt = POSIXt, factor = factor, complex = complex,
                          raw = raw, null = null,
                          na = if (missing(na)) NULL else na,
                          auto_unbox = auto_unbox, digits = digits,
                          pretty = pretty, force = force, ...)
  text <- .writer_call(opts, .Call(glazelite_to_json, x, opts))
  .as_json(text)
}

.as_json <- function(x) structure(x, class = c("glazelite_json", "json"))

#' @export
print.glazelite_json <- function(x, ...) {
  cat(x, "\n", sep = "")
  invisible(x)
}

#' Write JSON directly to a file
#'
#' The document is written incrementally. Its total size may exceed 2 GB; the
#' input R object must still fit in R memory. For generated batches, use
#' [stream_out()].
#'
#' The document is first written to a temporary file in the directory of
#' `path` and moved into place once it is complete, so an existing file at
#' `path` is left untouched when writing fails.
#' @param x An R object, as for [toJSON()].
#' @param path Destination file path.
#' @param ... Options passed on to [toJSON()], such as `auto_unbox`,
#'   `dataframe`, `digits` or `pretty`.
#' @return The path, invisibly.
#' @seealso [read_json()] to read the file back, [stream_out()] for
#'   newline-delimited JSON.
#' @examplesIf glazelite_available()
#' path <- tempfile(fileext = ".json")
#' write_json(data.frame(id = 1:3, name = c("A", "B", "C")), path)
#' readLines(path, warn = FALSE)
#' read_json(path, simplifyVector = TRUE)
#' unlink(path)
#' @export
write_json <- function(x, path, ...) {
  path <- .check_path(path)
  opts <- .writer_options(...)
  tmp <- tempfile(pattern = paste0(".", basename(path), "-"),
                  tmpdir = dirname(path))
  on.exit(unlink(tmp), add = TRUE)
  .writer_call(opts, .Call(glazelite_write_json, x, tmp, opts))
  if (!file.rename(tmp, path)) stop("could not move completed JSON file into place")
  invisible(path)
}

#' Stream batches as newline-delimited JSON
#'
#' `x` may be a data frame, a list of records, or a zero-argument function
#' returning successive batches and finally `NULL`. Each data-frame row or
#' list element is written as one JSON record. This never creates the full
#' output as an R string.
#'
#' When `con` is a file path, the records are written to a temporary file in
#' the same directory, which is moved into place once it is complete. When
#' `con` is a connection, the records are written to it `pagesize` at a time;
#' a connection that is not yet open is opened and closed again.
#' @param x A data frame, list of records, or batch-producing function.
#' @param con A file path or a connection, for example `gzfile("x.json.gz")`;
#'   by default the console, as in jsonlite.
#' @param pagesize Positive whole number of records written to a connection
#'   at a time, up to `.Machine$integer.max`.
#' @param verbose Accepted for compatibility with jsonlite and ignored.
#' @param prefix Text written before every record, such as the ASCII record
#'   separator of JSON text sequences (RFC 7464).
#' @param ... Options passed on to [toJSON()], such as `digits`, `factor` or
#'   `na`. `auto_unbox` defaults to `TRUE` here, and every record is written
#'   on one line.
#' @return The path, invisibly, or `NULL` when writing to a connection.
#' @seealso [stream_in()] to read newline-delimited JSON.
#' @examplesIf glazelite_available()
#' path <- tempfile(fileext = ".ndjson")
#'
#' # One record per data-frame row
#' stream_out(data.frame(id = 1:3, name = c("A", "B", "C")), path)
#' readLines(path)
#'
#' # Batches produced on demand by a function that finally returns NULL
#' i <- 0L
#' stream_out(function() {
#'   i <<- i + 1L
#'   if (i > 3L) return(NULL)
#'   data.frame(batch = i, value = c(0.5, 1.5))
#' }, path)
#' stream_in(path)
#'
#' # A connection, here compressed
#' zipped <- tempfile(fileext = ".ndjson.gz")
#' stream_out(data.frame(id = 1:3), gzfile(zipped))
#' stream_in(gzfile(zipped))
#' unlink(c(path, zipped))
#' @export
stream_out <- function(x, con = stdout(), pagesize = 500, verbose = TRUE,
                       prefix = "", ...) {
  .require_backend()
  pagesize <- .check_pagesize(pagesize)
  args <- list(...)
  if (!"auto_unbox" %in% names(args)) args$auto_unbox <- TRUE
  args$dataframe <- "rows"
  opts <- do.call(.writer_options, args)
  opts$dataframe <- "rows"
  opts$indent <- -1L
  # As in jsonlite, a prefix that is not a non-empty string is ignored.
  if (is.character(prefix) && length(prefix) && !is.na(prefix[1L]) &&
      nzchar(prefix[1L])) {
    opts$prefix <- enc2utf8(prefix[1L])
  }
  next_batch <- if (is.function(x)) x else {
    used <- FALSE
    function() {
      if (used) return(NULL)
      used <<- TRUE
      x
    }
  }
  if (inherits(con, "connection")) {
    if (!isOpen(con)) {
      open(con, "wb")
      on.exit(close(con), add = TRUE)
    }
    repeat {
      batch <- next_batch()
      if (is.null(batch)) break
      n <- if (is.data.frame(batch)) nrow(batch) else length(batch)
      from <- 1
      repeat {
        # Also runs once for an empty batch, so that its type is checked.
        to <- min(n, from + pagesize - 1)
        # Each page is written from its own rows, as jsonlite does: the writer
        # prepares all of what it is given, and formatting the date-times of
        # the whole batch for every page made 50000 rows take 43 seconds.
        page <- if (from == 1 && to >= n) batch
                else if (is.data.frame(batch)) batch[from:to, , drop = FALSE]
                else batch[from:to]
        text <- .writer_call(opts, .Call(glazelite_stream_batch, page, NULL, opts, NULL))
        writeLines(text, con, sep = "", useBytes = TRUE)
        from <- to + 1
        if (from > n) break
      }
    }
    return(invisible(NULL))
  }
  path <- .check_path(con)
  tmp <- tempfile(pattern = paste0(".", basename(path), "-"),
                  tmpdir = dirname(path))
  on.exit(unlink(tmp), add = TRUE)
  # Create the file even when the iterator yields no records.
  if (!file.create(tmp)) stop("cannot create output file")
  repeat {
    batch <- next_batch()
    if (is.null(batch)) break
    .writer_call(opts, .Call(glazelite_stream_batch, batch, tmp, opts, NULL))
  }
  if (!file.rename(tmp, path)) stop("could not move completed JSON file into place")
  invisible(path)
}

#' Mark a value as a JSON scalar
#'
#' By default a vector of length one is written as a JSON array with one
#' element. `unbox()` marks a single value so that [toJSON()] writes it as a
#' scalar, without unboxing every length-one vector as `auto_unbox = TRUE`
#' does. A data frame with one row is written as a single object.
#' @param x An atomic vector of length one, or a data frame with one row.
#' @return `x` with the additional class `"scalar"`; `NULL` is returned as is.
#' @seealso The `auto_unbox` argument of [toJSON()].
#' @examplesIf glazelite_available()
#' toJSON(list(id = unbox(1L), tags = "a"))
#' toJSON(list(first = unbox(data.frame(id = 1L, name = "A"))))
#' @export
unbox <- function(x) {
  if (is.null(x)) return(x)
  if (inherits(x, "POSIXt") && length(x) == 1L) {
    # A POSIXlt date-time is a list, but one value.
    class(x) <- c("scalar", class(x))
    return(x)
  }
  if (is.data.frame(x)) {
    if (nrow(x) != 1L) {
      stop("only data frames with one row can be unboxed, not ", nrow(x), " rows",
           call. = FALSE)
    }
  } else if (!is.atomic(x) || length(dim(x)) > 1L) {
    stop("only atomic vectors of length one and data frames with one row can be unboxed",
         call. = FALSE)
  } else if (length(x) != 1L) {
    stop("only vectors of length one can be unboxed, not length ", length(x),
         call. = FALSE)
  }
  class(x) <- c("scalar", class(x))
  x
}

# The options of the writer, for toJSON(), write_json() and stream_out(),
# and as a base for toTOML() and toYAML(). `na = NULL` means that `na` was
# not given. The arguments that jsonlite takes from `...` are matched here
# by name; other names in `...` are ignored, as jsonlite ignores them.
.writer_options <- function(dataframe = c("rows", "columns", "values"),
                            matrix = c("rowmajor", "columnmajor"),
                            Date = c("ISO8601", "epoch"),
                            POSIXt = c("string", "ISO8601", "epoch", "mongo"),
                            factor = c("string", "integer"),
                            complex = c("string", "list"),
                            raw = c("base64", "hex", "mongo", "int", "js"),
                            null = c("list", "null"), na = NULL,
                            auto_unbox = FALSE, digits = NA, pretty = FALSE,
                            force = FALSE, always_decimal = FALSE, UTC = FALSE,
                            rownames = NULL, keep_vec_names = FALSE,
                            json_verbatim = FALSE,
                            use_signif = inherits(digits, "AsIs"),
                            time_format = NULL, fun = c("source", "list"),
                            hms = c("string", "secs"), no_dots = FALSE,
                            indent, ...) {
  # jsonlite's toJSON() passes its own `indent` on, so a second one is an
  # error there.
  if (!missing(indent)) {
    stop("formal argument \"indent\" matched by multiple actual arguments",
         call. = FALSE)
  }
  # match.arg() with the choices given: its one-argument form looks them up
  # in the formals on every call, which doubled the time of a small toJSON().
  dataframe <- .pick(dataframe, c("rows", "columns", "values"))
  matrix <- .pick(matrix, c("rowmajor", "columnmajor"))
  Date <- .pick(Date, c("ISO8601", "epoch"))
  POSIXt <- .pick(POSIXt, c("string", "ISO8601", "epoch", "mongo"))
  factor <- .pick(factor, c("string", "integer"))
  complex <- .pick(complex, c("string", "list"))
  raw <- .pick(raw, c("base64", "hex", "mongo", "int", "js"))
  null <- .pick(null, c("list", "null"))
  fun <- .pick(fun, c("source", "list"))
  hms <- .pick(hms, c("string", "secs"))
  na_given <- !is.null(na)
  na <- if (na_given) match.arg(na, c("null", "string")) else "null"
  .check_flag(auto_unbox, "auto_unbox")
  .check_flag(force, "force")
  .check_flag(always_decimal, "always_decimal")
  .check_flag(UTC, "UTC")
  .check_flag(keep_vec_names, "keep_vec_names")
  .check_flag(json_verbatim, "json_verbatim")
  .check_flag(use_signif, "use_signif")
  .check_flag(no_dots, "no_dots")
  if (!is.null(rownames)) .check_flag(rownames, "rownames")
  if (!is.null(time_format) && (!is.character(time_format) ||
      length(time_format) != 1L || is.na(time_format))) {
    stop("time_format must be one string", call. = FALSE)
  }
  # The warnings and messages of the R functions that the writer calls; see
  # .writer_call().
  conditions <- new.env(parent = emptyenv())
  conditions$list <- list()
  list(dataframe = dataframe, matrix = matrix, Date = Date, POSIXt = POSIXt,
       factor = factor, raw = raw, null = null, na = na, na_given = na_given,
       auto_unbox = auto_unbox, digits = .check_digits(digits),
       digits_signif = use_signif, indent = .check_pretty(pretty),
       force = force, always_decimal = always_decimal,
       rownames = if (is.null(rownames)) NA else rownames,
       keep_vec_names = keep_vec_names, json_verbatim = json_verbatim,
       no_dots = no_dots,
       time_format = .callback(.time_formatter(POSIXt, UTC, time_format), conditions),
       convert = .callback(.converter(dataframe = dataframe, complex = complex, raw = raw,
                                      digits = digits,
                                      na = if (na_given) na, force = force, fun = fun,
                                      hms = hms),
                           conditions),
       keys = .callback(.object_keys(no_dots), conditions), prefix = "", toml = FALSE,
       yaml = FALSE, conditions = conditions)
}

# match.arg(arg, choices), with the default (all choices) taken without
# matching. The choices must be the defaults of the calling function.
.pick <- function(arg, choices) {
  if (identical(arg, choices)) choices[[1L]] else match.arg(arg, choices)
}

# `f` as the writer calls it from C++. The writer calls R through
# R_tryEvalSilent(), which hides the caller's condition handlers and
# restarts: warnings and messages are therefore kept in `conditions`, and
# signalled again by .writer_call() once the writer has returned; an error
# is returned as a value of class "glazelite_convert_error", whose message
# the writer gives as its error.
.callback <- function(f, conditions) {
  force(f)
  force(conditions)
  keep <- function(cond, restart) {
    conditions$list[[length(conditions$list) + 1L]] <- cond
    invokeRestart(restart)
  }
  function(...) {
    withCallingHandlers(
      tryCatch(f(...), error = function(e) {
        structure(conditionMessage(e), class = "glazelite_convert_error")
      }),
      warning = function(w) keep(w, "muffleWarning"),
      message = function(m) keep(m, "muffleMessage"))
  }
}

# Evaluates `expr`, a call of the writer with the options `opts`, and then
# signals the warnings and messages that its R callbacks raised (see
# .callback()), so that the caller's handlers see them, also when the writer
# fails.
.writer_call <- function(opts, expr) {
  result <- tryCatch(expr, error = function(e) e)
  conditions <- opts$conditions
  if (length(conditions$list)) {
    pending <- conditions$list
    conditions$list <- list()
    for (cond in pending) {
      if (inherits(cond, "warning")) warning(cond) else message(cond)
    }
  }
  if (inherits(result, "error")) {
    # The error names the function that the user called, such as toJSON().
    result$call <- sys.call(-1L)
    stop(result)
  }
  result
}

# Date-times are formatted by R, once per vector, so that time zones and
# daylight saving follow R's rules.
.time_formatter <- function(POSIXt, UTC, time_format = NULL) {
  force(POSIXt)
  force(UTC)
  force(time_format)
  function(x) {
    # I() would make format() call format.AsIs(), which takes the template
    # for a width.
    oldClass(x) <- setdiff(oldClass(x), c("AsIs", "scalar"))
    x <- as.POSIXct(x)
    if (POSIXt %in% c("epoch", "mongo")) return(floor(as.numeric(x) * 1000))
    template <- if (!is.null(time_format)) {
      time_format
    } else if (POSIXt == "string") {
      ""
    } else if (UTC) {
      "%Y-%m-%dT%H:%M:%SZ"
    } else {
      "%Y-%m-%dT%H:%M:%S"
    }
    as.vector(if (UTC) format(x, template, tz = "UTC") else format(x, template))
  }
}

# The keys of an object as jsonlite writes them (its cleannames()). The
# writer calls this only when it changes something: see object_keys() in
# src/glaze_writer.cpp.
.object_keys <- function(no_dots) {
  force(no_dots)
  function(names) {
    # make.unique() tells equal names in different encodings apart or not,
    # depending on where R keeps the strings; in UTF-8 they are the same.
    names <- enc2utf8(names)
    names[which(names == "")] <- NA_character_
    unnamed <- is.na(names)
    names[unnamed] <- as.character(seq_along(names))[unnamed]
    if (no_dots) names <- gsub(".", "_", names, fixed = TRUE)
    make.unique(names)
  }
}

# Rewrites a value that the writer has no native form for as jsonlite writes
# it, as a value that the writer has one for. `in_frame` is TRUE for a column
# of a data frame written as records or values, where jsonlite writes raw
# and complex columns differently. The writer calls the function from C++,
# so errors are returned as values of class "glazelite_convert_error"; JSON
# text to insert as it is has class "glazelite_verbatim".
.converter <- function(dataframe, complex, raw, digits, na, force, fun, hms) {
  o <- list(dataframe = dataframe, complex = complex, raw = raw, digits = digits, na = na,
            force = force, fun = fun, hms = hms)
  function(x, in_frame) {
    tryCatch(.convert(x, in_frame, o), error = function(e) {
      structure(conditionMessage(e), class = "glazelite_convert_error")
    })
  }
}

.verbatim <- function(text) structure(text, class = "glazelite_verbatim")

# Classes that the writer knows itself (see classify() in
# src/glaze_writer.cpp), and those that .convert() handles. "complex",
# "raw" and "function" are what unbox() adds for such vectors.
.native_classes <- c("factor", "ordered", "Date", "POSIXct", "POSIXlt",
                     "POSIXt", "integer64", "json", "numeric", "integer",
                     "character", "logical", "glazelite_json",
                     "glazelite_toml", "glazelite_yaml", "noquote", "ts",
                     "mts", "matrix", "array", "data.frame", "complex", "raw",
                     "function")
.converted_classes <- c("hms", "blob", "ITime", "vctrs_vctr")

.convert <- function(x, in_frame, o) {
  if (isS4(x)) return(.convert_s4(x, o$force))
  # I() and unbox() apply to the rewritten value.
  cls <- oldClass(x)
  mods <- cls[cls %in% c("AsIs", "scalar")]
  if (length(mods)) {
    # unbox() also adds the implicit class, such as "complex", which Re()
    # and Im() would keep.
    rest <- setdiff(cls, c(mods, class(unclass(x))))
    oldClass(x) <- if (length(rest)) rest
  }
  o$asis <- "AsIs" %in% mods
  y <- .convert_one(x, in_frame, o)
  if (length(mods) && is.atomic(y) && !is.null(y) &&
      !inherits(y, "glazelite_verbatim")) {
    oldClass(y) <- c(mods, oldClass(y))
  }
  y
}

.convert_one <- function(x, in_frame, o) {
  cls <- oldClass(x)
  first <- c(cls[cls %in% .converted_classes], NA_character_)[1L]
  if (!is.na(first)) {
    return(switch(first,
      hms = {
        out <- switch(o$hms, string = as.character(x),
                      secs = as.numeric(x, units = "secs"))
        out[is.na(x)] <- NA
        out
      },
      blob = if (o$raw == "base64") {
        vapply(unclass(x), function(r) if (is.null(r)) NA_character_ else .base64(r), "")
      } else {
        l <- unclass(x)
        attributes(l) <- list(names = names(x))
        l
      },
      ITime = as.character(x),
      vctrs_vctr = {
        # jsonlite writes the data unless another class has a method.
        rest <- setdiff(cls, "vctrs_vctr")
        if (any(rest %in% c(.native_classes, .converted_classes))) {
          oldClass(x) <- rest
          x
        } else {
          unclass(x)
        }
      }))
  }
  # Classes that change nothing here (a complex time series, say).
  cls <- setdiff(cls, .native_classes)
  if (length(cls)) return(.convert_other(x, o$force))
  switch(typeof(x),
    complex = .convert_complex(x, in_frame, o),
    raw = .convert_raw(x, in_frame, o),
    closure = , builtin = , special = if (o$fun == "source") deparse(x) else as.list(x),
    pairlist = as.vector(x, mode = "list"),
    .convert_other(x, o$force))
}

# jsonlite's method for objects of other classes.
.convert_other <- function(x, force) {
  cls <- class(x)
  if (!isTRUE(force)) stop("No method asJSON S3 class: ", cls[length(cls)])
  y <- unclass(x)
  # jsonlite writes the unclassed value if it has a method for it, and
  # otherwise {}. jsonlite writes {} for an integer vector without dim too,
  # which loses the data (jsonlite issue 479, summary() of a character vector
  # from R 4.6); glazelite writes its numbers, as for a double vector.
  if (class(y)[1L] %in% c("numeric", "integer", "logical", "character",
                          "complex", "raw", "list", "matrix", "array",
                          "function", "NULL", "pairlist")) {
    y
  } else {
    .verbatim("{}")
  }
}

.convert_s4 <- function(x, force) {
  if (inherits(x, "classRepresentation")) return(attributes(x)$slots)
  if (typeof(x) %in% c("double", "integer", "logical", "character", "complex",
                       "raw", "list")) {
    # A class that contains a basic type is written as that type.
    y <- x@.Data
    if (!is.null(names(x))) names(y) <- names(x)
    return(y)
  }
  if (!isTRUE(force)) stop("No method for S4 class:", class(x))
  attributes(x)
}

.convert_complex <- function(x, in_frame, o) {
  if (o$complex == "list") {
    if (in_frame) return(data.frame(real = Re(x), imaginary = Im(x)))
    # As in jsonlite, I() stays on the parts, and unbox() does not.
    parts <- list(real = Re(x), imaginary = Im(x))
    if (isTRUE(o$asis)) parts <- lapply(parts, I)
    return(parts)
  }
  # jsonlite's text, with as many significant digits as `digits` (15 for the
  # default, NA, where jsonlite fails).
  dims <- attributes(x)[c("dim", "dimnames")]
  s <- prettyNum(c(x), digits = if (is.na(o$digits)) 15L else o$digits)
  # With na = "string", jsonlite keeps the text of values that are not
  # finite ("NA", "NaN+1i", "Inf+0i"). With na = "null", and in records
  # (not in rows of values), they are missing. Without `na`, NA is missing
  # (as missing numbers are) and the others stay text.
  if (identical(o$na, "null") ||
      (in_frame && is.null(o$na) && o$dataframe == "rows")) {
    s[!is.finite(c(x))] <- NA_character_
  } else if (is.null(o$na)) {
    s[s == "NA"] <- NA_character_
  }
  if (!is.null(dims$dim)) {
    dim(s) <- dims$dim
    dimnames(s) <- dims$dimnames
  }
  s
}

.convert_raw <- function(x, in_frame, o) {
  # jsonlite writes a raw column of records as hexadecimal strings.
  if (in_frame) return(as.character.hexmode(x))
  keep_dim <- function(y) {
    if (!is.null(dim(x))) {
      dim(y) <- dim(x)
      dimnames(y) <- dimnames(x)
    }
    y
  }
  switch(o$raw,
    hex = keep_dim(as.character.hexmode(x)),
    int = keep_dim(as.integer(x)),
    js = .verbatim(paste0("(new Uint8Array([", paste(as.integer(x), collapse = ","), "]))")),
    mongo = {
      type <- attr(x, "type", exact = TRUE)
      type <- if (length(type)) type[[1L]] else 5
      .verbatim(paste0("{\"$binary\":", .json_scalar(as.vector(x)),
                       ",\"$type\":", .json_scalar(as.character(type)), "}"))
    },
    stop("a raw matrix or array cannot be written as base64; use raw = \"hex\" or \"int\""))
}

.scalar_options <- function() .writer_options(auto_unbox = TRUE)

# One JSON scalar, written by glazelite itself.
.json_scalar <- function(x) .Call(glazelite_to_json, x, .scalar_options())

# The base64 text of a raw vector, as the writer writes it.
.base64 <- function(x) base64_enc(as.vector(x, "raw"))

# Check before opening a connection or asking an iterator for a batch.
# Empty streams may never reach the native entry points.
.require_backend <- function() {
  if (!glazelite_available()) {
    stop("glazelite cannot be used on this system because it was built ",
         "without its readers and writers. See ?glazelite_available.",
         call. = FALSE)
  }
}

.check_pagesize <- function(x) {
  if (!is.numeric(x) || length(x) != 1L || !is.finite(x) ||
      x < 1 || x > .Machine$integer.max || x != floor(x)) {
    stop("pagesize must be a positive whole number up to .Machine$integer.max",
         call. = FALSE)
  }
  as.integer(x)
}

.check_flag <- function(x, name) {
  if (!is.logical(x) || length(x) != 1L || is.na(x)) {
    stop(name, " must be TRUE or FALSE", call. = FALSE)
  }
  invisible(NULL)
}

.check_path <- function(path) {
  if (!is.character(path) || length(path) != 1L || is.na(path) || !nzchar(path))
    stop("path must be one non-empty string", call. = FALSE)
  path.expand(path)
}

.check_digits <- function(digits) {
  if (length(digits) == 1L && (is.numeric(digits) || is.logical(digits))) {
    if (is.na(digits)) return(NA_integer_)
    if (is.numeric(digits) && is.finite(digits) && digits >= 0) {
      return(as.integer(min(digits, 22)))
    }
  }
  stop("digits must be NA or a single non-negative number", call. = FALSE)
}

.check_pretty <- function(pretty) {
  if (length(pretty) == 1L && !is.na(pretty)) {
    if (is.logical(pretty)) return(if (pretty) 2L else -1L)
    if (is.numeric(pretty) && is.finite(pretty) && pretty >= 0) {
      return(as.integer(min(pretty, 64)))
    }
  }
  stop("pretty must be TRUE, FALSE or a non-negative number of spaces",
       call. = FALSE)
}

.check_txt <- function(txt) {
  if (!is.character(txt) || length(txt) != 1L || is.na(txt))
    stop("txt must be one JSON string", call. = FALSE)
  invisible(NULL)
}

#' Reformat or check JSON text
#'
#' `prettify()` adds line breaks and indentation to JSON text and `minify()`
#' removes all optional whitespace. Neither changes the content: numbers and
#' strings are kept exactly as they are written. `validate()` tests whether a
#' string is valid JSON.
#' @param txt A length-one JSON string.
#' @param indent Number of spaces per indentation level.
#' @return `prettify()` and `minify()` return the reformatted JSON as a
#'   length-one character vector of class `c("glazelite_json", "json")`, and
#'   raise an error when `txt` is not valid JSON. `validate()` returns `TRUE`
#'   or `FALSE`; a `FALSE` result has an attribute `"err"` with a message.
#' @examplesIf glazelite_available()
#' json <- toJSON(list(id = 1L, tags = c("a", "b")), auto_unbox = TRUE)
#' prettify(json)
#' prettify(json, indent = 2)
#' minify('{ "id" : 1 , "tags" : [ "a", "b" ] }')
#' validate(json)
#' validate('{"id": 1')
#' @export
prettify <- function(txt, indent = 4) {
  .check_txt(txt)
  if (!is.numeric(indent) || length(indent) != 1L || !is.finite(indent) ||
      indent < 0 || indent > 64) {
    stop("indent must be a number between 0 and 64", call. = FALSE)
  }
  .as_json(.Call(glazelite_prettify, txt, as.integer(indent)))
}

#' @rdname prettify
#' @export
minify <- function(txt) {
  .check_txt(txt)
  .as_json(.Call(glazelite_minify, txt))
}

#' @rdname prettify
#' @export
validate <- function(txt) {
  .check_txt(txt)
  ok <- .Call(glazelite_validate, txt)
  if (!ok) attr(ok, "err") <- "invalid JSON input"
  ok
}

#' Parse JSON text with Glaze
#'
#' JSON objects become named lists, arrays become lists or, when simplified,
#' atomic vectors, matrices and data frames. JSON `null` becomes `NULL`, or
#' `NA` inside a simplified vector, matrix or data frame. `fromJSON()` takes
#' JSON text, a file, a URL or a connection, and simplifies by default;
#' `parse_json()` takes JSON text or a connection, and does not simplify by
#' default. The arguments are those of jsonlite.
#'
#' @section Input:
#' As in jsonlite, `txt` may be
#'
#' * a JSON string;
#' * a character vector, such as lines read from a file or the output of a
#'   command: its elements are joined with line breaks;
#' * a connection, which is read to its end (and opened and closed again if
#'   it is not open); the bytes are taken to be UTF-8;
#' * a URL starting with `http://` or `https://`, which is read with
#'   [base::url()];
#' * a file path, which is read as by [read_json()].
#'
#' A single string is taken as a URL or a file path only if it is shorter
#' than 2084 bytes and is not valid JSON, so that `fromJSON("1")` gives `1L`
#' even where a file named `1` exists. Text, a file or a connection that
#' starts with a UTF-8 byte-order mark gives a warning and is read without
#' it, as in jsonlite; a compressed file is decompressed. `parse_json()` reads no URL or file;
#' give it a connection, such as `file(path)`.
#'
#' @section Simplification:
#' With `simplifyVector = TRUE`, an array whose elements are all strings, all
#' booleans or all numbers (apart from `null`) becomes a character, logical,
#' integer or double vector. Numbers without a decimal point or a negative
#' exponent become integers when they fit R's integer range. For example,
#' `1e2` becomes `100L`, while `1.0` and `100e-2` are doubles. A single
#' double makes the entire numeric vector a double vector. Arrays that
#' mix these types, contain objects, or contain only `null` stay lists.
#'
#' With `simplifyMatrix = TRUE`, arrays of equally long arrays of scalars of
#' one type become a matrix, with one row per inner array. Deeper regular
#' nestings become arrays of three or more dimensions. This reverses what
#' [toJSON()] writes for a matrix or an array. Has no effect unless
#' `simplifyVector` is also `TRUE`.
#'
#' With `simplifyDataFrame = TRUE`, an array of objects becomes a data frame
#' with one row per object, as in jsonlite. A field that holds scalars of one
#' type becomes a vector, with `NA` where a record has `null` or lacks the
#' field. A field that holds arrays becomes a list column, and a field that
#' holds objects becomes a data frame column. A field that holds objects next
#' to other values, or objects that cannot form a data frame, also becomes a
#' list column. List columns have `NULL` for `null` and for missing fields;
#' if all their other values are atomic vectors, or all are data frames, an
#' empty array is an empty vector or data frame of that kind. Arrays of
#' objects in which a field holds scalars of different types stay lists of
#' records. As in jsonlite, the values in a data frame are simplified as if
#' `simplifyVector` were `TRUE`, also where it is `FALSE`.
#'
#' A data frame column has one column for every key that occurs in the
#' field's objects. That suits objects with the same few keys in every
#' record. Where the keys are data, such as an object that maps identifiers
#' to values, there is a column for every identifier, mostly filled with
#' `NA`, and the result can be many times larger than the JSON text. Use
#' `nestedDataFrame = FALSE` for such input: a field that holds objects is
#' then a list column with one named list per record. With `flatten = TRUE`,
#' data frame columns are replaced by their columns, as [flatten()] does.
#'
#' As in jsonlite, a field named `_row` that holds strings, numbers or
#' booleans gives the row names of the data frame instead of a column. This
#' is how [toJSON()] writes row names, so a data frame with row names comes
#' back with them. Numbers are truncated to integers, a missing name
#' becomes `"NA_1"`, `"NA_2"`, and so on, and duplicated names give a
#' warning and are made unique with [make.unique()] (strings) or replaced by
#' the row numbers.
#'
#' @section Large integers:
#' Integers beyond R's integer range are read as doubles, which hold them
#' exactly only up to 2^53. With `bigint_as_char = TRUE`, an integer that is
#' written without a fraction or an exponent, whose magnitude is greater
#' than 2^53 and fits a signed 64-bit integer, is read as a string with its
#' digits, as in jsonlite. Where such a string is part of a vector, a matrix
#' or a data frame column of numbers, that vector or column becomes a
#' character vector, as in jsonlite: whole numbers in R's integer range are
#' written as integers, other numbers as [as.character()] writes doubles.
#' The large integer still counts as a number when an array or a field also
#' holds strings: `[9007199254740993, "a"]` mixes numbers and strings and
#' stays a list, as every such array does here, where jsonlite returns a
#' character vector.
#' Numbers beyond the range of a double, such as `1e400` or `1e-400`, are
#' read as `Inf`, `-Inf` or 0, as in jsonlite.
#'
#' @param txt A JSON string, a character vector of lines, a connection, a URL
#'   or a file path; see the section Input.
#' @param json A JSON string, a character vector of lines, or a connection.
#' @param simplifyVector Simplify arrays of scalar values to atomic vectors.
#' @param simplifyDataFrame Simplify arrays of records to data frames.
#' @param simplifyMatrix Simplify regular arrays of arrays to matrices and
#'   higher-dimensional arrays. Has no effect unless `simplifyVector` is also
#'   `TRUE`.
#' @param flatten Whether data frame columns of data frames are flattened, as
#'   by [flatten()]. Has no effect unless `simplifyDataFrame` is `TRUE`.
#' @param ... Further arguments, by name:
#'   * `bigint_as_char`: `TRUE` to read large integers as strings; see the
#'     section Large integers. The default is `FALSE`.
#'   * `nestedDataFrame`: in a data frame, whether a field that holds objects
#'     becomes a data frame column, as in jsonlite (`TRUE`, the default), or,
#'     if `FALSE`, a list column of named lists. Has no effect unless
#'     `simplifyDataFrame` is in effect. jsonlite has no such argument.
#'   * `simplifyDate`, `homoList` and `simplifySubMatrix`, arguments of
#'     jsonlite's internal simplification, are accepted and ignored, and
#'     `columnmajor = TRUE` is an error. `unicode` and `validate`, which
#'     jsonlite no longer uses, give a message.
#'
#'   As in jsonlite, any other argument is an error when some simplification
#'   is on, and is ignored when all simplification is off. For
#'   `simplifyDataFrame` and `simplifyMatrix`, the default of
#'   `parse_json()` and [read_json()] is `simplifyVector`.
#' @return An R object: a named list for a JSON object; a list, atomic vector,
#'   matrix, array or data frame for a JSON array; a length-one vector for a
#'   JSON scalar; and `NULL` for JSON `null`.
#' @seealso [toJSON()] for the reverse conversion, [read_json()] to parse a
#'   file, [flatten()] and [rbind_pages()] for the data frames.
#' @examplesIf glazelite_available()
#' fromJSON('{"id": 1, "tags": ["a", "b"], "ok": true}')
#' fromJSON('[1, 2.5, null]')
#' fromJSON('[[1, 2, 3], [4, 5, 6]]')
#' fromJSON('[{"id": 1, "name": "A"}, {"id": 2, "name": "B"}]')
#' str(fromJSON('[{"id": 1, "tags": ["a", "b"], "at": {"x": 0.5, "y": 2}},
#'               {"id": 2, "tags": [], "at": {"x": 1.5}}]'))
#' fromJSON('[{"id": 1}, {"id": 2}]', simplifyDataFrame = FALSE)
#'
#' # Lines of text are joined
#' fromJSON(c("[1,", "2]"))
#'
#' # Nested data frames, as they are or flattened
#' points <- '[{"id": 1, "at": {"x": 0.5, "y": 2}}, {"id": 2, "at": {"x": 1.5}}]'
#' str(fromJSON(points))
#' fromJSON(points, flatten = TRUE)
#'
#' # Objects whose keys are data: one column per key, or one list per record
#' by_name <- '[{"id": 1, "score": {"ann": 3}}, {"id": 2, "score": {"bob": 5}}]'
#' fromJSON(by_name)$score
#' fromJSON(by_name, nestedDataFrame = FALSE)$score
#'
#' # Integers beyond 2^53
#' fromJSON('[1, 9007199254740993]')
#' fromJSON('[1, 9007199254740993]', bigint_as_char = TRUE)
#'
#' # parse_json() does not simplify unless asked to
#' parse_json('{"id": 1, "tags": ["a", "b"]}')
#' parse_json('{"id": 1, "tags": ["a", "b"]}', simplifyVector = TRUE)
#' @export
fromJSON <- function(txt, simplifyVector = TRUE,
                     simplifyDataFrame = simplifyVector,
                     simplifyMatrix = simplifyVector, flatten = FALSE, ...) {
  if (!is.character(txt) && !inherits(txt, "connection")) {
    stop("Argument 'txt' must be a JSON string, URL or file.", call. = FALSE)
  }
  # Before a connection or a URL is read.
  .require_backend()
  opts <- .reader_options(simplifyVector, simplifyDataFrame, simplifyMatrix,
                          flatten, ...)
  # As in jsonlite: a short string that is not JSON may be a URL or a file.
  if (is.character(txt) && length(txt) == 1L && !is.na(txt) &&
      nchar(txt, type = "bytes") < 2084L && !.Call(glazelite_validate, txt)) {
    if (grepl("^https?://", txt, useBytes = TRUE)) {
      txt <- .open_url(txt)
    } else if (file.exists(txt)) {
      return(.read_json_file(path.expand(txt), opts))
    }
  }
  .read_json_input(txt, opts)
}

#' @rdname fromJSON
#' @export
parse_json <- function(json, simplifyVector = FALSE, ...) {
  # jsonlite takes the first number of a numeric vector as its text.
  if ((is.numeric(json) || is.logical(json)) && !is.object(json) && length(json)) {
    json <- as.character(json[[1L]])
  }
  if (!is.character(json) && !inherits(json, "connection")) {
    stop("Argument 'json' must be a JSON string or a connection.", call. = FALSE)
  }
  .require_backend()
  .read_json_input(json, .reader_options(simplifyVector = simplifyVector, ...))
}

# The options of the readers, matched as jsonlite matches them: positional
# arguments after the simplification switches are `unicode`, `validate` and
# `bigint_as_char`, as in jsonlite's parse_and_simplify().
.reader_options <- function(simplifyVector = TRUE,
                            simplifyDataFrame = simplifyVector,
                            simplifyMatrix = simplifyVector, flatten = FALSE,
                            unicode = TRUE, validate = TRUE,
                            bigint_as_char = FALSE, nestedDataFrame = TRUE,
                            ...) {
  if (!missing(unicode)) {
    message("Argument unicode has been deprecated. glazelite always parses unicode.")
  }
  if (!missing(validate)) {
    message("Argument validate has been deprecated. glazelite always validates JSON while parsing.")
  }
  .check_flag(simplifyVector, "simplifyVector")
  .check_flag(simplifyDataFrame, "simplifyDataFrame")
  .check_flag(simplifyMatrix, "simplifyMatrix")
  .check_flag(flatten, "flatten")
  .check_flag(bigint_as_char, "bigint_as_char")
  .check_flag(nestedDataFrame, "nestedDataFrame")
  # jsonlite passes the remaining arguments to its simplify(), which does
  # not take unknown ones, and drops them when it does not simplify.
  if (simplifyVector || simplifyDataFrame || simplifyMatrix) {
    .simplify_options(...)
  }
  list(simplifyVector = simplifyVector, simplifyDataFrame = simplifyDataFrame,
       simplifyMatrix = simplifyMatrix, flatten = flatten,
       bigint_as_char = bigint_as_char, nestedDataFrame = nestedDataFrame)
}

# The arguments of jsonlite's internal simplify() that fromJSON() passes on.
# glazelite does not convert MongoDB dates (simplifyDate) and has its own
# rules for empty arrays (homoList); a column-major matrix is not built.
.simplify_options <- function(simplifyDate = TRUE, homoList = TRUE,
                              columnmajor = FALSE, simplifySubMatrix = TRUE) {
  if (isTRUE(columnmajor)) {
    stop("columnmajor = TRUE is not supported: matrices are read with one row ",
         "per inner array", call. = FALSE)
  }
  invisible(NULL)
}

# Parses JSON text (a string or a character vector of lines) or the content
# of a connection.
.read_json_input <- function(txt, opts) {
  if (inherits(txt, "connection")) {
    txt <- .read_connection(txt)
  } else if (length(txt) != 1L) {
    txt <- paste(txt, collapse = "\n")
  }
  .after_reading(.Call(glazelite_from_json, txt, opts$simplifyVector,
                       opts$simplifyDataFrame, opts$simplifyMatrix,
                       opts$nestedDataFrame, opts$bigint_as_char), opts)
}

# Reads a file with the native reader, which does not hold the text as an R
# string, so that files over 2 GB can be read. A compressed file is read
# through an R connection, which decompresses it.
.read_json_file <- function(path, opts) {
  read <- .Call(glazelite_read_json, path, opts$simplifyVector,
                opts$simplifyDataFrame, opts$simplifyMatrix,
                opts$nestedDataFrame, opts$bigint_as_char)
  if (inherits(read, "glazelite_compressed_file")) {
    return(.read_json_input(file(path), opts))
  }
  if (read[[2L]]) .warn_bom()
  .after_reading(read[[1L]], opts)
}

.after_reading <- function(x, opts) {
  if (opts$flatten && opts$simplifyDataFrame) .flatten_all(x) else x
}

.warn_bom <- function() {
  warning("JSON string contains (illegal) UTF8 byte-order-mark!", call. = FALSE)
}

# The content of a connection, read to its end: as bytes (raw) from a binary
# connection, which is how jsonlite reads one, and as lines joined with line
# breaks from one that is open in text mode, such as a textConnection().
.read_connection <- function(con) {
  if (!isOpen(con)) {
    open(con, "rb")
    on.exit(close(con), add = TRUE)
  }
  if (identical(summary(con)$text, "text")) {
    return(paste(.read_ndjson_lines(con, what = "JSON"), collapse = "\n"))
  }
  chunks <- list()
  repeat {
    bytes <- readBin(con, "raw", 1048576L)
    if (!length(bytes)) break
    chunks[[length(chunks) + 1L]] <- bytes
  }
  bytes <- if (length(chunks)) unlist(chunks, use.names = FALSE) else raw(0)
  if (length(bytes) >= 3L && identical(bytes[1:3], as.raw(c(0xef, 0xbb, 0xbf)))) {
    .warn_bom()
    bytes <- bytes[-(1:3)]
  }
  bytes
}

# A connection to a URL, with the Accept header that jsonlite sends.
.open_url <- function(url) {
  base::url(url, headers = c(Accept = "application/json, text/*, */*"))
}

#' Parse a JSON file with Glaze
#'
#' Reads the file into native memory and parses it directly without loading it
#' as an R string, so files larger than R's 2 GB string limit can be read as
#' long as the file and the parsed R object fit in memory. Use [stream_in()]
#' with a `handler` to process large NDJSON files page by page.
#'
#' As in jsonlite, `read_json()` returns nested lists unless
#' `simplifyVector = TRUE`, and `simplifyDataFrame` and `simplifyMatrix`
#' default to `simplifyVector`. A file that starts with a UTF-8 byte-order
#' mark gives a warning and is read without it, and a compressed file
#' (gzip, bzip2 or xz) is decompressed, as in jsonlite.
#' @param path Input file path, or a URL starting with `http://`, `https://`,
#'   `ftp://`, `ftps://` or `file://`, which is read with [base::url()], as
#'   jsonlite reads it with [file()].
#' @param simplifyVector Simplify arrays of scalar values to atomic vectors.
#' @param ... Further arguments of [fromJSON()], such as `simplifyDataFrame`,
#'   `simplifyMatrix`, `flatten`, `bigint_as_char` and `nestedDataFrame`.
#' @inherit fromJSON return
#' @seealso [write_json()] to write a JSON file, [stream_in()] for
#'   newline-delimited JSON.
#' @examplesIf glazelite_available()
#' path <- tempfile(fileext = ".json")
#' write_json(list(id = 1L, values = c(1.5, 2.5)), path, auto_unbox = TRUE)
#' read_json(path)
#' read_json(path, simplifyVector = TRUE)
#' unlink(path)
#' @export
read_json <- function(path, simplifyVector = FALSE, ...) {
  path <- .check_path(path)
  opts <- .reader_options(simplifyVector = simplifyVector, ...)
  # jsonlite reads `path` with file(), which also opens URLs.
  if (grepl("^(https?|ftps?|file)://", path, ignore.case = TRUE, useBytes = TRUE)) {
    .require_backend()
    return(.read_json_input(.open_url(path), opts))
  }
  .read_json_file(path, opts)
}

#' Read newline-delimited JSON in pages
#'
#' Each non-empty line is parsed as one JSON record. Supply a `handler` to
#' process the input page by page without collecting all of it in memory.
#' Records are simplified as the elements of one JSON array would be by
#' [fromJSON()]; with a `handler`, each page is simplified on its own.
#'
#' JSON text is UTF-8, and a file path is read as UTF-8 without converting
#' it. For a file in another encoding, name the encoding in `encoding`; R then
#' converts the text while reading, which is several times slower. That
#' conversion passes through the encoding of the R session. In a session
#' that is not UTF-8, a character that the session's encoding lacks is
#' therefore an error.
#' @param con An input path or an R connection. A path may name a file
#'   compressed with gzip, bzip2 or xz, which is decompressed while reading. A
#'   connection that is not yet open is opened for reading and closed again
#'   on exit.
#' @param handler Optional function called for each page. When absent, pages
#'   are collected and returned.
#' @param pagesize Positive whole number of lines read per page when a
#'   `handler` is given, up to `.Machine$integer.max`.
#' @param verbose Accepted for compatibility with jsonlite and ignored.
#' @param ... Options for the records, by name, as in jsonlite:
#'   `simplifyVector` (default `TRUE`), `simplifyDataFrame` and
#'   `simplifyMatrix` (default `simplifyVector`) and `flatten` (default
#'   `FALSE`), which mean what they mean for [fromJSON()]; and two of
#'   glazelite: `nestedDataFrame` (default `TRUE`, see [fromJSON()]) and
#'   `encoding`, the encoding of the file when `con` is a path: `"UTF-8"`
#'   (the default) or a name that [iconv()] knows, such as `"latin1"` or
#'   `"UTF-16LE"`. For a connection, give the encoding when the connection is
#'   created, as in `file(path, encoding = "latin1")`. Any other argument is
#'   an error, as in jsonlite.
#' @return Without a `handler`, the collected records: a data frame when all
#'   records are objects that can form one (see [fromJSON()]) and
#'   `simplifyDataFrame = TRUE`, otherwise a list or vector with one element
#'   per record. With a `handler`, `NULL`, invisibly.
#' @seealso [stream_out()] to write newline-delimited JSON, [rbind_pages()]
#'   to combine pages.
#' @examplesIf glazelite_available()
#' path <- tempfile(fileext = ".ndjson")
#' stream_out(data.frame(id = 1:5, value = c(0.5, 1.5, 2.5, 3.5, 4.5)), path)
#'
#' stream_in(path)
#'
#' # Process two records at a time instead of collecting them
#' total <- 0
#' stream_in(path, handler = function(page) total <<- total + sum(page$value),
#'           pagesize = 2)
#' total
#'
#' # Collect the pages and combine them
#' pages <- list()
#' stream_in(path, handler = function(page) pages[[length(pages) + 1]] <<- page,
#'           pagesize = 2)
#' rbind_pages(pages)
#' unlink(path)
#' @export
stream_in <- function(con, handler = NULL, pagesize = 500L, verbose = FALSE, ...) {
  .require_backend()
  opts <- .stream_options(...)
  simplifyVector <- opts$simplifyVector
  simplifyDataFrame <- opts$simplifyDataFrame
  simplifyMatrix <- opts$simplifyMatrix
  nestedDataFrame <- opts$nestedDataFrame
  pagesize <- .check_pagesize(pagesize)
  if (!is.null(handler) && !is.function(handler)) {
    stop("handler must be a function or NULL", call. = FALSE)
  }
  if (opts$flatten && simplifyDataFrame) {
    if (!is.null(handler)) {
      user_handler <- handler
      handler <- function(page) user_handler(.flatten_all(page))
    }
    after <- .flatten_all
  } else {
    after <- identity
  }
  utf8 <- .is_utf8(opts$encoding)
  # Whether the lines that readLines() returns are UTF-8 as they are.
  mark <- FALSE
  if (is.character(con)) {
    path <- .check_path(con)
    if (utf8) {
      if (is.null(handler)) {
        records <- .Call(glazelite_read_ndjson, path, simplifyVector,
                         simplifyDataFrame, simplifyMatrix, nestedDataFrame)
        if (!inherits(records, "glazelite_compressed_file")) {
          return(if (is.null(records)) data.frame() else after(records))
        }
      } else if (.stream_pages(path, handler, pagesize, simplifyVector,
                               simplifyDataFrame, simplifyMatrix,
                               nestedDataFrame)) {
        return(invisible(NULL))
      }
      # A compressed file: R decompresses it, and does not convert the text.
      con <- file(path, open = "rt")
      mark <- TRUE
    } else {
      if (!file.exists(path)) stop("cannot open file '", path, "'", call. = FALSE)
      con <- file(path, encoding = opts$encoding)
      # file(open = "rt") would report an unknown encoding as "invalid
      # connection" only. R may already have destroyed the connection.
      tryCatch(open(con, "rt"), error = function(e) {
        try(close(con), silent = TRUE)
        stop("cannot read the file with encoding \"", opts$encoding, "\": ",
             conditionMessage(e), call. = FALSE)
      })
    }
    on.exit(close(con), add = TRUE)
  } else if (inherits(con, "connection")) {
    if (!utf8) {
      stop("encoding applies to a file path; for a connection, give the ",
           "encoding when creating it, as in file(path, encoding = \"latin1\")",
           call. = FALSE)
    }
    if (!isOpen(con)) {
      # readLines() would otherwise reopen the connection for every page.
      open(con, "rt")
      on.exit(close(con), add = TRUE)
    }
  } else {
    stop("con must be a file path or a connection", call. = FALSE)
  }
  if (is.null(handler)) {
    # Simplification needs all records at once, so parse them together.
    records <- .Call(glazelite_from_ndjson, .read_ndjson_lines(con, mark = mark),
                     simplifyVector, simplifyDataFrame, simplifyMatrix,
                     nestedDataFrame, 0)
    return(if (is.null(records)) data.frame() else after(records))
  }
  # Records on the pages before, so that an error names a record by its
  # number in the input and not within its page. A line that holds nothing
  # but JSON whitespace is no record.
  seen <- 0
  repeat {
    lines <- .read_ndjson_lines(con, pagesize, mark)
    if (!length(lines)) break
    page <- .Call(glazelite_from_ndjson, lines, simplifyVector,
                  simplifyDataFrame, simplifyMatrix, nestedDataFrame, seen)
    seen <- seen + sum(grepl("[^ \t\r\n]", lines, useBytes = TRUE))
    if (!is.null(page)) handler(page)
  }
  invisible(NULL)
}

# The options of stream_in(): those that jsonlite's post_process() takes, and
# glazelite's own. Any other argument is an error, as in jsonlite.
.stream_options <- function(simplifyVector = TRUE,
                            simplifyDataFrame = simplifyVector,
                            simplifyMatrix = simplifyVector, flatten = FALSE,
                            nestedDataFrame = TRUE, encoding = "UTF-8") {
  .check_flag(simplifyVector, "simplifyVector")
  .check_flag(simplifyDataFrame, "simplifyDataFrame")
  .check_flag(simplifyMatrix, "simplifyMatrix")
  .check_flag(flatten, "flatten")
  .check_flag(nestedDataFrame, "nestedDataFrame")
  list(simplifyVector = simplifyVector, simplifyDataFrame = simplifyDataFrame,
       simplifyMatrix = simplifyMatrix, flatten = flatten,
       nestedDataFrame = nestedDataFrame, encoding = encoding)
}

# readLines() truncates lines at embedded NULs. Allow only its harmless
# missing-final-newline warning, using the same translated message as R.
# `mark`: the lines are UTF-8 and are marked as such instead of being taken
# for text in the native encoding.
.read_ndjson_lines <- function(con, n = -1L, mark = FALSE, what = "NDJSON") {
  encoding <- if (mark) "UTF-8" else "unknown"
  withCallingHandlers(readLines(con, n = n, warn = TRUE, encoding = encoding), warning = function(w) {
    incomplete <- gettext("incomplete final line found on '%s'", domain = "R")
    if (identical(conditionMessage(w), sprintf(incomplete, summary(con)$description))) {
      invokeRestart("muffleWarning")
    }
    stop("cannot read ", what, " input (", conditionMessage(w), ")", call. = FALSE)
  })
}

# Reads a plain file page by page in C++ and calls `handler` for each page
# that holds a record. Returns FALSE, having done nothing, for a compressed
# file. `piece` is the number of bytes read from the file at a time; only the
# tests set it, to move the piece boundaries.
.stream_pages <- function(path, handler, pagesize, simplifyVector,
                          simplifyDataFrame, simplifyMatrix, nestedDataFrame,
                          piece = 1048576L) {
  reader <- .Call(glazelite_ndjson_open, path, piece)
  if (is.null(reader)) return(FALSE)
  on.exit(.Call(glazelite_ndjson_close, reader), add = TRUE)
  repeat {
    page <- .Call(glazelite_ndjson_page, reader, pagesize, simplifyVector,
                  simplifyDataFrame, simplifyMatrix, nestedDataFrame)
    if (is.null(page)) break
    if (!is.null(page[[1L]])) handler(page[[1L]])
  }
  TRUE
}

# Whether `encoding` names UTF-8, which needs no conversion.
.is_utf8 <- function(encoding) {
  if (!is.character(encoding) || length(encoding) != 1L || is.na(encoding) ||
      !nzchar(encoding)) {
    stop("encoding must be one string, such as \"UTF-8\" or \"latin1\"",
         call. = FALSE)
  }
  toupper(encoding) %in% c("UTF-8", "UTF8", "UTF-8-BOM")
}
