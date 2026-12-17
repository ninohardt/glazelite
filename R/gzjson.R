#' Compressed JSON
#'
#' Write JSON text compressed with zlib, as a raw vector or as base64 text,
#' and read it back, as `jsonlite::as_gzjson_raw()` and its relatives do.
#' The JSON text is that of [toJSON()] and is read with [fromJSON()], with
#' their arguments and defaults; the compression is that of
#' [memCompress()] with `type = "gzip"`, which writes the zlib format (RFC
#' 1950), the same bytes as jsonlite for the same JSON text.
#' `parse_gzjson_raw()` also reads the gzip format (RFC 1952).
#'
#' @param x An R object, as for [toJSON()].
#' @param buf A raw vector with the compressed JSON text.
#' @param b64 Base64 text of the compressed JSON text, as for
#'   [base64_dec()].
#' @param ... Arguments passed on to [toJSON()] or [fromJSON()].
#' @return `as_gzjson_raw()` a raw vector, `as_gzjson_b64()` a string,
#'   `parse_gzjson_raw()` and `parse_gzjson_b64()` the R object.
#' @examplesIf glazelite_available()
#' buf <- as_gzjson_raw(mtcars)
#' length(buf)
#' head(parse_gzjson_raw(buf))
#'
#' b64 <- as_gzjson_b64(list(id = 1L, tags = c("a", "b")), auto_unbox = TRUE)
#' b64
#' parse_gzjson_b64(b64)
#' @export
as_gzjson_raw <- function(x, ...) {
  memCompress(toJSON(x = x, ...), "gzip")
}

#' @rdname as_gzjson_raw
#' @export
as_gzjson_b64 <- function(x, ...) {
  base64_enc(as_gzjson_raw(x = x, ...))
}

#' @rdname as_gzjson_raw
#' @export
parse_gzjson_raw <- function(buf, ...) {
  json <- rawToChar(memDecompress(buf, "gzip"))
  Encoding(json) <- "UTF-8"
  fromJSON(json, ...)
}

#' @rdname as_gzjson_raw
#' @export
parse_gzjson_b64 <- function(b64, ...) {
  parse_gzjson_raw(base64_dec(b64), ...)
}
