#' Flatten nested data frames
#'
#' A data frame read from JSON records has a data frame column for each field
#' that holds objects. `flatten()` replaces each such column by its columns,
#' named with the name of the field, a dot and the name of the inner column,
#' such as `point.x`. The other columns come first, in their order, followed
#' by the columns of the data frame columns. This is what jsonlite's
#' `flatten()` returns, and what `fromJSON(flatten = TRUE)` does to every
#' data frame it reads.
#'
#' List columns are kept as they are.
#' @param x A data frame.
#' @param recursive Whether data frame columns inside data frame columns are
#'   flattened as well. If `FALSE`, only the top level is flattened.
#' @return A data frame of class `"data.frame"` with automatic row names, or
#'   `x` itself when it has no data frame column.
#' @seealso [fromJSON()], whose `flatten` argument does this while reading.
#' @examplesIf glazelite_available()
#' x <- fromJSON('[{"id": 1, "at": {"x": 0.5, "y": {"z": 2}}},
#'                 {"id": 2, "at": {"x": 1.5}}]')
#' str(x)
#' str(flatten(x))
#' str(flatten(x, recursive = FALSE))
#' @export
flatten <- function(x, recursive = TRUE) {
  if (!is.data.frame(x)) stop("x must be a data frame", call. = FALSE)
  .check_flag(recursive, "recursive")
  nested <- vapply(x, is.data.frame, logical(1), USE.NAMES = FALSE)
  if (!any(nested)) return(x)
  n <- .row_names_info(x, 2L)
  columns <- unclass(x)
  parts <- list(columns[!nested])
  for (j in which(nested)) {
    inner <- unclass(if (recursive) flatten(columns[[j]]) else columns[[j]])
    attributes(inner) <- list(names = .prefixed(names(columns)[j], names(inner)))
    parts[[length(parts) + 1L]] <- inner
  }
  out <- do.call(c, parts)
  # jsonlite sets these row names; for no rows they are character(0).
  structure(out, class = "data.frame",
            row.names = if (n) .set_row_names(n) else character(0))
}

# The names that base R's c() gives the columns `inner` of a data frame
# column named `prefix`, which are what jsonlite gives them.
.prefixed <- function(prefix, inner) {
  if (!nzchar(prefix) || !length(inner)) return(inner)
  out <- paste(prefix, inner, sep = ".")
  blank <- !nzchar(inner)
  if (any(blank)) {
    out[blank] <- if (length(inner) == 1L) prefix else paste0(prefix, which(blank))
  }
  out
}

# fromJSON(flatten = TRUE): flattens every data frame in `x`, from the
# innermost out, as jsonlite flattens each data frame while it builds them.
.flatten_all <- function(x) {
  if (!is.list(x)) return(x)
  frame <- is.data.frame(x)
  # The row names as stored, compact or not (attributes() would expand them).
  rows <- if (frame) .row_names_info(x, 0L)
  # The reader stores automatic row names compactly; others come from a
  # "_row" column.
  from_field <- frame && .row_names_info(x) > 0L
  inner <- which(vapply(x, is.list, logical(1), USE.NAMES = FALSE))
  if (length(inner)) {
    kept <- attributes(x)
    x <- unclass(x)
    for (i in inner) x[[i]] <- .flatten_all(x[[i]])
    attributes(x) <- kept
    if (frame) attr(x, "row.names") <- rows
  }
  if (!frame) return(x)
  # jsonlite flattens before it sets the row names from a "_row" field.
  x <- flatten(x, recursive = FALSE)
  attr(x, "row.names") <- rows
  # jsonlite removes the "_row" column after flattening, which leaves
  # names(x) as character(0) when no column is left.
  if (from_field && !length(x)) names(x) <- character()
  x
}

#' Combine data frames by rows
#'
#' Binds a list of data frames, such as the pages that [stream_in()] gives
#' to a handler, into one data frame, as jsonlite's `rbind_pages()` does.
#' Unlike [rbind()], the data frames may have different columns: a column
#' that a data frame lacks is `NA` in its rows (`NULL` in a list column).
#' Columns are in the order in which they first occur.
#'
#' Columns of different types are combined as jsonlite combines them (with
#' the rules of the 'vctrs' package): logical, integer and double give the
#' widest of them; factors give a factor with the levels of all; a factor
#' and a character vector give a character vector; `Date` and `POSIXct`
#' give `POSIXct`; data frame columns are combined in the same way, and list
#' columns are joined. Other combinations, such as numbers and strings, are
#' an error. A column of only `NA` (logical) takes the type of the others.
#' @param pages A list of data frames. `NULL` elements are skipped.
#' @return A data frame. Row names, also those of data frame columns, are
#'   kept where some data frame has row names of its own, as in jsonlite:
#'   rows without one are named `"...<row>"`, and repeated names get
#'   `"...<row>"` appended. Otherwise they are automatic.
#' @seealso [stream_in()].
#' @examplesIf glazelite_available()
#' a <- fromJSON('[{"id": 1, "name": "A"}, {"id": 2, "name": "B"}]')
#' b <- fromJSON('[{"id": 3, "score": 0.5, "at": {"x": 1}}]')
#' rbind_pages(list(a, NULL, b))
#' @export
rbind_pages <- function(pages) {
  if (!is.list(pages) || is.data.frame(pages)) {
    stop("pages must be a list of data frames", call. = FALSE)
  }
  pages <- pages[!vapply(pages, is.null, logical(1), USE.NAMES = FALSE)]
  if (!all(vapply(pages, is.data.frame, logical(1), USE.NAMES = FALSE))) {
    stop("pages must be a list of data frames", call. = FALSE)
  }
  if (!length(pages)) return(data.frame())
  sizes <- vapply(pages, .row_names_info, integer(1), 2L, USE.NAMES = FALSE)
  .bind_frames(pages, sizes)
}

# Binds data frames by rows; an element of `frames` may be NULL for a data
# frame column that a page lacks, with its number of rows in `sizes`.
.bind_frames <- function(frames, sizes) {
  keys <- unique(unlist(lapply(frames, names), use.names = FALSE))
  columns <- lapply(keys, function(key) {
    parts <- lapply(frames, function(f) {
      if (!is.null(f) && key %in% names(f)) .subset2(f, match(key, names(f))) else NULL
    })
    .bind_column(parts, sizes, key)
  })
  names(columns) <- if (is.null(keys)) character() else keys
  structure(columns, row.names = .bound_row_names(frames, sizes), class = "data.frame")
}

# The kind of a column for combining: see .bind_column().
.column_kind <- function(x) {
  if (is.null(x)) return("missing")
  if (is.data.frame(x)) return("frame")
  if (is.factor(x)) return("factor")
  if (inherits(x, "Date")) return("Date")
  if (inherits(x, "POSIXct")) return("POSIXct")
  if (is.object(x)) return("other")
  if (is.matrix(x) && is.atomic(x)) return("matrix")
  if (is.list(x)) return("list")
  if (is.logical(x) && is.null(dim(x)) && all(is.na(x))) return("unspecified")
  switch(typeof(x), logical = "logical", integer = "integer",
         double = "double", character = "character", "other")
}

.bind_column <- function(parts, sizes, key) {
  kinds <- vapply(parts, .column_kind, character(1), USE.NAMES = FALSE)
  present <- kinds[!kinds %in% c("missing", "unspecified")]
  incompatible <- function() {
    stop("Can't combine column `", key, "` of types ",
         paste(unique(present), collapse = " and "), call. = FALSE)
  }
  if (!length(present)) {
    target <- "logical"
  } else if (all(present %in% c("logical", "integer", "double"))) {
    target <- c("logical", "integer", "double")[max(match(present, c("logical", "integer", "double")))]
  } else if (all(present %in% c("character", "factor"))) {
    target <- if (all(present == "factor")) "factor" else "character"
  } else if (all(present %in% c("Date", "POSIXct"))) {
    target <- if (all(present == "Date")) "Date" else "POSIXct"
  } else if (all(present == "list")) {
    target <- "list"
  } else if (all(present == "frame")) {
    target <- "frame"
  } else if (all(present == "matrix")) {
    if (length(unique(vapply(parts[kinds == "matrix"], ncol, 1L))) != 1L) incompatible()
    target <- "matrix"
  } else if (all(present == "other")) {
    classes <- lapply(parts[kinds == "other"], class)
    if (length(unique(classes)) != 1L) incompatible()
    target <- "other"
  } else {
    incompatible()
  }
  if (target == "frame") {
    frames <- lapply(parts, function(p) if (is.data.frame(p)) p else NULL)
    return(.bind_frames(frames, sizes))
  }
  first <- parts[[match(target, kinds, nomatch = 1L)]]
  if (target == "matrix") {
    # Rows are stacked, as in jsonlite; a page without the column adds rows
    # of NA.
    pieces <- lapply(seq_along(parts), function(i) {
      if (kinds[i] == "matrix") parts[[i]] else matrix(NA, sizes[i], ncol(first))
    })
    out <- do.call(rbind, pieces)
    dimnames(out) <- if (!is.null(colnames(first))) list(NULL, colnames(first))
    return(out)
  }
  # A list column, also one with a class such as I(), is filled with NULL.
  fill_null <- target == "list" || (target == "other" && is.list(first))
  pieces <- vector("list", length(parts))
  for (i in seq_along(parts)) {
    p <- parts[[i]]
    pieces[[i]] <- if (kinds[i] %in% c("missing", "unspecified")) {
      if (fill_null) vector("list", sizes[i]) else rep(NA, sizes[i])
    } else switch(target,
      factor = as.character(p),
      POSIXct = as.numeric(if (inherits(p, "Date")) as.POSIXct(p) else p),
      Date = unclass(p),
      other = unclass(p),
      list = unclass(p),
      as.vector(p)
    )
  }
  values <- unlist(pieces, recursive = FALSE, use.names = FALSE)
  if (is.null(values)) values <- if (fill_null) list() else logical()
  switch(target,
    logical = as.logical(values),
    integer = as.integer(values),
    double = as.double(values),
    character = as.character(values),
    # exclude = NULL keeps an NA level, as made by addNA().
    factor = factor(values, levels = unique(unlist(
      lapply(parts[kinds == "factor"], levels), use.names = FALSE)), exclude = NULL),
    Date = structure(as.double(values), class = "Date"),
    POSIXct = structure(as.double(values), class = c("POSIXct", "POSIXt"),
                        tzone = attr(first, "tzone")),
    list = if (is.list(values)) values else as.list(values),
    other = {
      a <- attributes(first)
      a$names <- NULL
      attributes(values) <- a
      values
    }
  )
}

# Row names as jsonlite's rbind_pages() gives them, also to data frame
# columns: automatic, unless some page (NULL: none) has names of its own. Then rows without one are named "...<row>",
# and a name that repeats gets "...<row>" appended to each occurrence.
.bound_row_names <- function(pages, sizes) {
  own <- vapply(pages, function(p) !is.null(p) && is.character(attr(p, "row.names")), logical(1))
  n <- sum(sizes)
  if (!any(own)) return(.set_row_names(n))
  names <- unlist(lapply(seq_along(pages), function(i) {
    if (own[i]) attr(pages[[i]], "row.names") else character(sizes[i])
  }), use.names = FALSE)
  rows <- seq_len(n)
  blank <- is.na(names) | !nzchar(names)
  names[blank] <- paste0("...", rows[blank])
  repeated <- names %in% names[duplicated(names)] & !blank
  names[repeated] <- paste0(names[repeated], "...", rows[repeated])
  names
}
