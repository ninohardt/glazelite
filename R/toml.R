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
#' * The floats `inf` and `nan` become `Inf` and `NaN`.
#'
#' An array of dates becomes a `Date` vector, and a key that holds a date in
#' every table of an array of tables becomes a `Date` column. An array of
#' arrays of dates becomes a list with one `Date` vector for each inner
#' array, because a matrix cannot hold dates. An array that mixes dates with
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
