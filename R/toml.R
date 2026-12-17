#' Read TOML
#'
#' `fromTOML()` reads TOML text and `readTOML()` reads a TOML file. A document
#' gives the R object that [fromJSON()] gives for the same data written as
#' JSON: tables become named lists, arrays become vectors, and an array of
#' tables becomes a data frame. The arguments are those of [fromJSON()] and
#' mean the same.
#'
#' TOML has values that JSON lacks:
#'
#' * A date such as `1979-05-27` becomes a `Date`.
#' * A date with a time becomes a `POSIXct` in the time zone `"UTC"`. One
#'   written without an offset, such as `1979-05-27T07:32:00`, is read as if
#'   it were UTC, so that the result does not depend on the time zone of the
#'   computer.
#' * A time of day alone, such as `07:32:00`, stays a string.
#' * The second 60 is a leap second and is read as the first second of the
#'   next minute, as [as.POSIXct()] reads it. In a date and time with an
#'   offset it must be 23:59:60 in UTC on the last day of a month, as RFC
#'   3339 requires; elsewhere it is an error.
#' * The floats `inf` and `nan` become `Inf` and `NaN`.
#'
#' An array of dates becomes a `Date` vector, and a key that holds a date in
#' every table of an array of tables becomes a `Date` column. An array of
#' arrays of dates becomes a list with one `Date` vector for each inner
#' array, at any depth, because a matrix cannot hold dates. An array that mixes dates with
#' other strings, or dates with dates that have a time, holds them as
#' strings, written as in the document. An integer outside the range of R's
#' integers becomes a double, as in [fromJSON()].
#'
#' The reader follows TOML 1.1. A key that is defined twice is an error, as
#' the format requires, and so is text that is not valid UTF-8. A string or
#' a key with the character U+0000 is an error as well, because R strings
#' cannot hold it. Errors name the line of the document. A line end inside a
#' multi-line string is read as `"\n"`, also where the file ends its lines
#' with a carriage return and a line feed.
#'
#' @param txt TOML text: one string, or a character vector with one element
#'   for each line. A file path is not read; use `readTOML()` for a file.
#' @param path Path of a TOML file.
#' @param nestedDataFrame In a data frame, whether a field that holds tables
#'   becomes a data frame column, as in jsonlite, or, if `FALSE`, a list
#'   column of named lists. Has no effect unless `simplifyDataFrame` is
#'   `TRUE`. See the section Simplification of [fromJSON()].
#' @inheritParams fromJSON
#' @return A named list.
#' @examples
#' if (glazelite_available()) {
#'   fromTOML('
#'   title = "Example"
#'   released = 2026-12-14
#'
#'   [server]
#'   ports = [8001, 8002]
#'
#'   [[user]]
#'   name = "Ann"
#'   admin = true
#'
#'   [[user]]
#'   name = "Bob"
#'   admin = false
#'   ')
#' }
#' @export
fromTOML <- function(txt, simplifyVector = TRUE,
                     simplifyDataFrame = simplifyVector,
                     simplifyMatrix = simplifyVector,
                     nestedDataFrame = TRUE) {
  .require_backend()
  if (!is.character(txt) || !length(txt) || anyNA(txt)) {
    stop("txt must be TOML text: one string, or a character vector with one ",
         "element for each line", call. = FALSE)
  }
  txt <- enc2utf8(txt)
  if (length(txt) > 1L) txt <- paste(txt, collapse = "\n")
  .Call(glazelite_from_toml, txt, simplifyVector, simplifyDataFrame,
        simplifyMatrix, nestedDataFrame)
}

#' @rdname fromTOML
#' @export
readTOML <- function(path, simplifyVector = TRUE,
                     simplifyDataFrame = simplifyVector,
                     simplifyMatrix = simplifyVector,
                     nestedDataFrame = TRUE) {
  .require_backend()
  path <- .check_path(path)
  # Opening a directory is no error on every system.
  if (dir.exists(path)) stop("cannot open file '", path, "'", call. = FALSE)
  .Call(glazelite_read_toml, path, simplifyVector, simplifyDataFrame,
        simplifyMatrix, nestedDataFrame)
}

#' Write TOML
#'
#' `toTOML()` converts an R object to TOML text and `writeTOML()` writes that
#' text to a file. An object means for TOML what it means for [toJSON()]: a
#' named list is a table, an unnamed list or a vector is an array, a data
#' frame is an array of tables with one table for each row, a matrix is an
#' array of arrays, and a factor is written as its labels. [fromTOML()]
#' reads the text back.
#'
#' The top level of a TOML document is a table, so `x` must be a named list.
#' A data frame is given a name by putting it in one: `list(people = df)`.
#' TOML allows a key once in a table, so a name that occurs twice in a list
#' is an error. A member without a name is written with the empty key `""`.
#'
#' Values:
#'
#' * An integer is written as a TOML integer and a double as a float, always
#'   with a decimal point or an exponent, so that each is read back as the
#'   type it had. `Inf`, `-Inf` and `NaN` are written as `inf`, `-inf` and
#'   `nan`.
#' * A `Date` is written as a date and a `POSIXct` or `POSIXlt` as a date
#'   with a time in UTC, to the microsecond.
#' * A string is written in double quotes with the escapes of the format.
#'
#' TOML has no missing value. A cell of a data frame that is `NA` is left
#' out of its row, as [toJSON()] leaves it out, and [fromTOML()] reads it
#' back as missing. So is a cell of a list column that is `NULL` or a single
#' `NA`, and a cell of a factor whose level is `NA` (made with [addNA()]).
#' `NaN` is written as `nan`. `NA` or `NULL` anywhere else is an error that
#' names the member, also an `NA` inside a longer vector in a list column.
#'
#' A member of a list that is a table, or an array of tables, can be written
#' as a section (`[name]` or `[[name]]`). TOML has no place for a plain
#' value after a section, so a list in which a plain value follows a table
#' cannot be written with sections in its order. `layout` says which of the
#' two gives way:
#'
#' * `"ordered"`, the default, keeps the order of the members, so that
#'   [fromTOML()] returns them in that order. A table is a section where no
#'   plain value follows it in its list. A table that a plain value follows
#'   is written with dotted keys (`name.key = value`), and such an array of
#'   tables as an array of inline tables.
#' * `"sections"` writes every table and every array of tables as a section.
#'   In each table the plain values are written first and the sections after
#'   them, each group in its order. [fromTOML()] returns the same values, the
#'   plain ones before the tables.
#'
#' The two give the same text for a list whose plain values come before its
#' tables, as in a file that was read with [fromTOML()] and had no dotted
#' keys or inline tables.
#'
#' With `layout = "ordered"`, [fromTOML()] returns an object identical to
#' `x` for lists of vectors, matrices, data frames, dates and times in UTC,
#' with these exceptions, which are those of [toJSON()] and [fromJSON()]: a
#' factor comes back as strings and a time in another time zone as the same
#' instant in UTC; an unnamed list of single values of one type is written
#' like a vector and comes back as that vector, and one of tables with
#' single values as a data frame; the names of a vector and the class of
#' [I()] are not kept; row names are written as the column `_row` and come
#' back as that column; a data frame without rows and an empty vector come
#' back as an empty list; a column that is missing in every row is gone, and
#' a column that is missing in the first row moves behind the others.
#'
#' With `auto_unbox = TRUE`, the default, a vector of length one is written
#' as a single value. This differs from [toJSON()], whose default writes it
#' as an array of one, because a TOML file mostly holds single values.
#' Wrap a vector in [I()] to write it as an array whatever its length. With
#' `auto_unbox = FALSE` every vector is an array unless it is marked with
#' [unbox()].
#'
#' @param x A named list.
#' @param auto_unbox Whether a vector of length one is written as a single
#'   value and not as an array of one.
#' @param digits The number of decimal places for doubles, as in [toJSON()].
#'   `NA`, the default, writes the shortest text that reads back as the same
#'   number.
#' @param layout `"ordered"` to keep the order of the members of a list,
#'   or `"sections"` to write every table as a section, with the plain
#'   values of each table before its sections. See the details.
#' @return `toTOML()` returns the TOML text as one string of class
#'   `glazelite_toml`, which prints as the text. `writeTOML()` returns the
#'   path, invisibly.
#' @seealso [fromTOML()] and [readTOML()] to read TOML.
#' @examples
#' if (glazelite_available()) {
#'   config <- list(
#'     title = "Example",
#'     released = as.Date("2026-12-14"),
#'     server = list(host = "localhost", ports = c(8001L, 8002L)),
#'     user = data.frame(name = c("Ann", "Bob"), admin = c(TRUE, FALSE))
#'   )
#'   toml <- toTOML(config)
#'   toml
#'   identical(fromTOML(toml), config)
#' }
#' @export
toTOML <- function(x, auto_unbox = TRUE, digits = NA, layout = c("ordered", "sections")) {
  .require_backend()
  layout <- match.arg(layout)
  # An empty vector and NULL would be written like an empty list.
  if (!is.list(x) || is.data.frame(x)) stop("the top level of a TOML document is a table: x must be a named list")
  opts <- .toml_options(auto_unbox, digits)
  text <- .writer_call(opts, .Call(glazelite_to_toml, x, opts, layout == "sections"))
  structure(text, class = "glazelite_toml")
}

#' @rdname toTOML
#' @param path Destination file path. The text is first written to a
#'   temporary file in the directory of `path` and moved into place once it
#'   is complete.
#' @param ... Arguments passed on to `toTOML()`.
#' @export
writeTOML <- function(x, path, ...) {
  .require_backend()
  path <- .check_path(path)
  toml <- toTOML(x, ...)
  tmp <- tempfile(pattern = paste0(".", basename(path), "-"),
                  tmpdir = dirname(path))
  on.exit(unlink(tmp), add = TRUE)
  writeBin(charToRaw(toml), tmp)
  if (!file.rename(tmp, path)) stop("could not move the completed TOML file into place")
  invisible(path)
}

#' @export
print.glazelite_toml <- function(x, ...) {
  cat(x, sep = "")
  invisible(x)
}

# The options of the JSON writer with which it writes for TOML: see
# glaze_toml_write.cpp.
.toml_options <- function(auto_unbox, digits) {
  opts <- .writer_options(dataframe = "rows", Date = "ISO8601", POSIXt = "ISO8601",
                          factor = "string", null = "null", na = "null",
                          auto_unbox = auto_unbox, digits = digits, pretty = FALSE,
                          always_decimal = TRUE, UTC = TRUE, rownames = NULL)
  opts$toml <- TRUE
  # The writer formats a date with a time itself, from seconds since 1970.
  opts$time_format <- .callback(function(x) as.numeric(as.POSIXct(x)), opts$conditions)
  opts
}
