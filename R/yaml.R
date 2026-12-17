#' Read YAML
#'
#' `fromYAML()` reads YAML text and `readYAML()` reads a YAML file. A document
#' gives the R object that [fromJSON()] gives for the same data written as
#' JSON: mappings become named lists, sequences become vectors, and a sequence
#' of mappings becomes a data frame. The arguments are those of [fromJSON()]
#' and mean the same.
#'
#' Plain values are read by the rules of YAML 1.2 (its core schema), which are
#' not those of YAML 1.1 that some other readers follow:
#'
#' * `true` and `false` are logical values, in the spellings `true`, `True`
#'   and `TRUE`. The words `yes`, `no`, `on`, `off`, `y` and `n` are strings.
#' * `null`, `Null`, `NULL`, `~` and a value that is left out are null: `NULL`
#'   in a list, and a missing value in a vector or a data frame.
#' * Numbers are integers and doubles as in [fromJSON()], so an integer
#'   outside the range of R's integers becomes a double. `0x1F` and `0o17`
#'   are integers, `.inf`, `-.inf` and `.nan` are `Inf`, `-Inf` and `NaN`,
#'   and `1e3` is the number 1000. Forms of YAML 1.1 are strings: `1_000`
#'   (with an underscore), `0b11` (binary), `-0x1F` and `0X1F`.
#' * Everything else is a string, and so are dates and times: YAML 1.2 has no
#'   type for them.
#'
#' Anchors and aliases are resolved, so a value that is defined once and used
#' in several places is there in each of them. A merge key (`<<`) is not part
#' of YAML 1.2 and is read as an ordinary key with that name. A key that is
#' not a string is read as its text: the key `1` gives the name `"1"`.
#'
#' A document gives one R object. Text that holds several documents is an
#' error that names the line on which the second one begins. An empty
#' document gives `NULL`.
#'
#' A key that a mapping gives more than once is an error in YAML. As in
#' [fromJSON()], the last value is kept; `fromYAML()` gives a warning that
#' names the first such key.
#'
#' Text that is not valid UTF-8 is an error, and so is a string or a key with
#' the character U+0000, which R strings cannot hold. Sequences and mappings
#' can be nested 64 levels deep. Errors name the line of the document.
#'
#' The reader is the one of the 'Glaze' library. It ignores a tag that an
#' application defines, such as `!mytype`: a mapping or a sequence with such
#' a tag is read as it is written, and a single value as a string. Of the
#' tags of YAML itself, `!!str` makes a plain value a string; `!!binary`
#' data stays the text it is written as.
#'
#' @param txt YAML text: one string, or a character vector with one element
#'   for each line. A file path is not read; use `readYAML()` for a file.
#' @param path Path of a YAML file.
#' @param nestedDataFrame In a data frame, whether a field that holds
#'   mappings becomes a data frame column, as in jsonlite, or, if `FALSE`, a
#'   list column of named lists. Has no effect unless `simplifyDataFrame` is
#'   `TRUE`. See the section Simplification of [fromJSON()].
#' @inheritParams fromJSON
#' @return An R object: a named list for a mapping, a vector, a list or a
#'   data frame for a sequence, a vector of length one for a single value,
#'   and `NULL` for an empty document.
#' @seealso [toYAML()] and [writeYAML()] to write YAML, [fromTOML()] for
#'   TOML.
#' @examples
#' if (glazelite_available()) {
#'   fromYAML("
#'   title: Example
#'   answer: yes        # a string in YAML 1.2
#'   server:
#'     ports: [8001, 8002]
#'   users:
#'     - name: Ann
#'       admin: true
#'     - name: Bob
#'       admin: false
#'   ")
#' }
#' @export
fromYAML <- function(txt, simplifyVector = TRUE,
                     simplifyDataFrame = simplifyVector,
                     simplifyMatrix = simplifyVector,
                     nestedDataFrame = TRUE) {
  .require_backend()
  if (!is.character(txt) || !length(txt) || anyNA(txt)) {
    stop("txt must be YAML text: one string, or a character vector with one ",
         "element for each line", call. = FALSE)
  }
  txt <- enc2utf8(txt)
  if (length(txt) > 1L) txt <- paste(txt, collapse = "\n")
  .Call(glazelite_from_yaml, txt, simplifyVector, simplifyDataFrame,
        simplifyMatrix, nestedDataFrame)
}

#' @rdname fromYAML
#' @export
readYAML <- function(path, simplifyVector = TRUE,
                     simplifyDataFrame = simplifyVector,
                     simplifyMatrix = simplifyVector,
                     nestedDataFrame = TRUE) {
  .require_backend()
  path <- .check_path(path)
  # Opening a directory is no error on every system.
  if (dir.exists(path)) stop("cannot open file '", path, "'", call. = FALSE)
  .Call(glazelite_read_yaml, path, simplifyVector, simplifyDataFrame,
        simplifyMatrix, nestedDataFrame)
}

#' Write YAML
#'
#' `toYAML()` converts an R object to YAML text and `writeYAML()` writes that
#' text to a file. An object means for YAML what it means for [toJSON()]: a
#' named list is a mapping, an unnamed list or a vector is a sequence, a data
#' frame is a sequence of mappings with one mapping for each row, a matrix is
#' a sequence of sequences, and a factor is written as its labels.
#' [fromYAML()] reads the text back.
#'
#' The layout follows from the kind of each value and not from its size:
#'
#' * A mapping is written as a block, with one `key: value` on each line.
#' * A sequence of single values, which is what a vector gives, is written on
#'   one line: `[1, 2, 3]`.
#' * Any other sequence is written as a block, with one `- item` on each
#'   line.
#' * A string is written on one line: as it is where every YAML reader takes
#'   the text for a string, and in double quotes with escapes otherwise.
#'
#' Values:
#'
#' * An integer is written as an integer and a double always with a decimal
#'   point or an exponent, so that each is read back as the type it had.
#'   `Inf`, `-Inf` and `NaN` are written as `.inf`, `-.inf` and `.nan`.
#' * `NA` and `NULL` are written as `null`, also in the rows of a data frame.
#' * A string is put in quotes when a reader could take it for something
#'   else. That holds for text such as `"yes"`, `"no"`, `"null"`, `"~"`,
#'   `"1e3"` and `"2026-12-14"`, which readers of YAML 1.1, among them the
#'   'yaml' package and 'PyYAML', turn into a logical value, a number or a
#'   date, and for every string that starts with a digit or holds `:` or
#'   `#`. The text therefore reads the same with those readers as with
#'   [fromYAML()].
#' * A `Date` is written as a date (`2026-12-14`) and a `POSIXct` or
#'   `POSIXlt` as a date with a time in UTC (`2026-12-14T10:00:00Z`), to the
#'   microsecond, both without quotes. YAML 1.2 has no type for them, so
#'   [fromYAML()] reads them back as strings; a reader of YAML 1.1 reads
#'   them as a date and a time.
#'
#' YAML allows a key once in a mapping, so a name that occurs twice in a list
#' is an error. A member without a name in a list that has names is written
#' with the empty key `""`.
#'
#' [fromYAML()] returns an object identical to `x` for vectors, matrices,
#' data frames and lists of them, with these exceptions, which are those of
#' [toJSON()] and [fromJSON()]: a `Date` or a time comes back as a string
#' and a factor as strings; `NA` as a member of a list comes back as `NULL`,
#' a vector that holds nothing but `NA` as a list of `NULL`, and a column
#' that holds nothing but `NA` as a logical one; an
#' unnamed list of single values of one type is written like a vector and
#' comes back as that vector, and one of mappings with single values as a
#' data frame; the names of a vector and the class of [I()] are not kept;
#' row names are written as the column `_row` and come back as that column;
#' a data frame without rows and an empty vector come back as an empty list.
#' Read with `simplifyVector = FALSE`, a list of lists, strings, numbers,
#' logical values and `NULL` comes back identical.
#'
#' Two limits come from the reader. [fromYAML()] reads sequences and mappings
#' 64 levels deep, and an object that is nested deeper is an error in
#' `toYAML()`. YAML allows 1024 characters in a key; a longer name is
#' written all the same and [fromYAML()] reads it, but other YAML readers
#' may refuse the text.
#'
#' With `auto_unbox = TRUE`, the default, a vector of length one is written
#' as a single value. This differs from [toJSON()], whose default writes it
#' as an array of one, because a YAML file mostly holds single values. Wrap
#' a vector in [I()] to write it as a sequence whatever its length. With
#' `auto_unbox = FALSE` every vector is a sequence unless it is marked with
#' [unbox()].
#'
#' @param x An R object: a list, a vector, a data frame, a matrix or `NULL`.
#' @param auto_unbox Whether a vector of length one is written as a single
#'   value and not as a sequence of one.
#' @param digits The number of decimal places for doubles, as in [toJSON()].
#'   `NA`, the default, writes the shortest text that reads back as the same
#'   number.
#' @return `toYAML()` returns the YAML text as one string of class
#'   `glazelite_yaml`, which prints as the text. `writeYAML()` returns the
#'   path, invisibly.
#' @seealso [fromYAML()] and [readYAML()] to read YAML.
#' @examples
#' if (glazelite_available()) {
#'   config <- list(
#'     title = "Example",
#'     answer = "yes",
#'     server = list(host = "localhost", ports = c(8001L, 8002L)),
#'     users = data.frame(name = c("Ann", "Bob"), admin = c(TRUE, FALSE))
#'   )
#'   yaml <- toYAML(config)
#'   yaml
#'   identical(fromYAML(yaml), config)
#' }
#' @export
toYAML <- function(x, auto_unbox = TRUE, digits = NA) {
  .require_backend()
  opts <- .yaml_options(auto_unbox, digits)
  text <- .writer_call(opts, .Call(glazelite_to_yaml, x, opts))
  structure(text, class = "glazelite_yaml")
}

#' @rdname toYAML
#' @param path Destination file path. The text is first written to a
#'   temporary file in the directory of `path` and moved into place once it
#'   is complete.
#' @param ... Arguments passed on to `toYAML()`.
#' @export
writeYAML <- function(x, path, ...) {
  .require_backend()
  path <- .check_path(path)
  yaml <- toYAML(x, ...)
  tmp <- tempfile(pattern = paste0(".", basename(path), "-"),
                  tmpdir = dirname(path))
  on.exit(unlink(tmp), add = TRUE)
  writeBin(charToRaw(yaml), tmp)
  if (!file.rename(tmp, path)) stop("could not move the completed YAML file into place")
  invisible(path)
}

#' @export
print.glazelite_yaml <- function(x, ...) {
  cat(x, sep = "")
  invisible(x)
}

# The options of the JSON writer with which it writes for YAML: see
# glaze_yaml_write.cpp.
.yaml_options <- function(auto_unbox, digits) {
  opts <- .writer_options(dataframe = "rows", Date = "ISO8601", POSIXt = "ISO8601",
                          factor = "string", null = "null", na = "null",
                          auto_unbox = auto_unbox, digits = digits, pretty = FALSE,
                          always_decimal = TRUE, UTC = TRUE, rownames = NULL)
  opts$yaml <- TRUE
  # The writer formats a date with a time itself, from seconds since 1970.
  opts$time_format <- .callback(function(x) as.numeric(as.POSIXct(x)), opts$conditions)
  opts
}
