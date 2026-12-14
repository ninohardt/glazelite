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
#'   and `1e3` is the number 1000.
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
#' application defines, such as `!mytype`, and reads the value as if the tag
#' were not there. Of the tags of YAML itself, `!!str` makes a plain value a
#' string; `!!binary` data stays the text it is written as.
#'
#' @param txt YAML text: one string, or a character vector with one element
#'   for each line. A file path is not read; use `readYAML()` for a file.
#' @param path Path of a YAML file.
#' @inheritParams fromJSON
#' @return An R object: a named list for a mapping, a vector, a list or a
#'   data frame for a sequence, a vector of length one for a single value,
#'   and `NULL` for an empty document.
#' @seealso [fromTOML()] for TOML.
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
