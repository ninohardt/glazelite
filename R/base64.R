#' Encode and decode base64
#'
#' Convert binary data to base64 text and back, with the rules of
#' `jsonlite::base64_enc()` and its relatives, so that the results are the
#' same. These functions need no JSON code and work on every build of
#' glazelite, also where [glazelite_available()] is `FALSE`.
#'
#' `base64_enc()` starts a new line after every 72 characters, and so ends
#' the text with a newline when the input has a multiple of 54 bytes;
#' `base64url_enc()` uses the URL-safe alphabet (`-` and `_` in place of `+`
#' and `/`) and leaves out the padding (`=`), but keeps these line breaks.
#'
#' `base64_dec()` skips every character outside the base64 alphabet, such as
#' line breaks and spaces, but also `-` and `_`. The number of the remaining
#' characters must be a multiple of four. Each group of four gives three
#' bytes, and the padding of the last group shortens the result.
#' `base64url_dec()` first replaces `-` and `_` by `+` and `/`, removes line
#' breaks and adds the padding that the length of the text calls for; it
#' decodes only the first element of a character vector.
#'
#' @param input A raw vector or a character vector. The elements of a
#'   character vector are joined with newlines, and its bytes are encoded or
#'   decoded as they are, without a change of encoding. For the encoders,
#'   `NULL` gives `NA`. The decoders read a raw vector as the text its bytes
#'   spell; jsonlite's `base64url_dec()` decodes the hexadecimal text of its
#'   first byte instead.
#' @return The encoders return a string, the decoders a raw vector.
#' @examples
#' base64_enc("Hello, world!")
#' rawToChar(base64_dec("SGVsbG8sIHdvcmxkIQ=="))
#' base64url_enc(as.raw(c(251, 255, 191)))
#' base64url_dec("-_-_")
#' @export
base64_enc <- function(input) {
  if (is.null(input)) return(NA_character_)
  .Call(glazelite_base64_encode, .base64_input(input), FALSE)
}

#' @rdname base64_enc
#' @export
base64_dec <- function(input) {
  .Call(glazelite_base64_decode, .base64_input(input), FALSE)
}

#' @rdname base64_enc
#' @export
base64url_enc <- function(input) {
  if (is.null(input)) return(NA_character_)
  .Call(glazelite_base64_encode, .base64_input(input), TRUE)
}

#' @rdname base64_enc
#' @export
base64url_dec <- function(input) {
  # The bytes of the text, as base64_dec() takes them; jsonlite decodes the
  # hexadecimal text of the first byte instead.
  if (is.raw(input)) input <- rawToChar(input)
  if (is.character(input) && length(input) == 1L && !is.na(input)) {
    # NULL for text that is not all ASCII.
    out <- .Call(glazelite_base64_decode, input, TRUE)
    if (!is.null(out)) return(out)
  }
  text <- gsub("[\r\n]", "", chartr("-_", "+/", input))[[1]]
  padding <- nchar(text) %% 4L
  if (padding > 0L) text <- paste0(text, strrep("=", 4L - padding))
  base64_dec(text)
}

# The bytes to encode or decode; the same checks and the same message as
# jsonlite. The C++ code reads the bytes of a single string itself.
.base64_input <- function(input) {
  if (is.character(input)) {
    if (length(input) == 1L && !is.na(input)) return(input)
    input <- charToRaw(paste(input, collapse = "\n"))
  }
  stopifnot(is.raw(input))
  input
}
