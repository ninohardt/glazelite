# glazelite_available() reports whether the package was built with its JSON
# reader and writer. Where it was not (a C++ standard library without the
# C++20 concepts), every function that needs them must stop with an error
# that explains this, instead of crashing or returning something.
library(glazelite)

available <- glazelite_available()
stopifnot(is.logical(available), length(available) == 1L, !is.na(available))
cat("glazelite_available():", available, "\n")

# The other test scripts do nothing on a build without the reader and the
# writer, so such a build passes every check. Where it must not be chosen,
# as in this package's own continuous integration, GLAZELITE_REQUIRE_BACKEND
# turns it into a failure.
if (!available && nzchar(Sys.getenv("GLAZELITE_REQUIRE_BACKEND"))) {
  stop("this build has no readers and writers, but GLAZELITE_REQUIRE_BACKEND is set")
}
if (available && nzchar(Sys.getenv("GLAZELITE_REQUIRE_FALLBACK"))) {
  stop("the forced fallback test unexpectedly built the JSON backend")
}

if (available) {
  stopifnot(identical(as.character(toJSON(1:3)), "[1,2,3]"))
  stopifnot(identical(unserializeJSON(serializeJSON(1:3)), 1:3))
  stopifnot(identical(parse_gzjson_b64(as_gzjson_b64(1:3)), 1:3))
  stopifnot(identical(fromJSON("[1,2,3]"), 1:3))
  stopifnot(identical(fromTOML("a = [1, 2, 3]"), list(a = 1:3)))
  stopifnot(identical(unclass(toTOML(list(a = 1:3))), "a = [1, 2, 3]\n"))
  stopifnot(identical(fromYAML("a: [1, 2, 3]"), list(a = 1:3)))
  stopifnot(identical(unclass(toYAML(list(a = 1:3))), "a: [1, 2, 3]\n"))
} else {
  path <- tempfile(fileext = ".json")
  writeLines("[1,2,3]", path)
  out <- tempfile(fileext = ".json")
  writeLines("original", out)
  toml <- tempfile(fileext = ".toml")
  writeLines("a = 1", toml)
  called <- FALSE
  iterator <- function() {
    called <<- TRUE
    NULL
  }
  input <- file(path, "rt")
  binary <- file(path, "rb")
  output <- file(out)
  calls <- list(
    toJSON = function() toJSON(1:3),
    write_json = function() write_json(1:3, out),
    stream_out_path = function() stream_out(data.frame(a = 1:2), out),
    stream_out_connection = function() stream_out(data.frame(a = 1:2), output),
    stream_out_iterator = function() stream_out(iterator, out),
    fromJSON = function() fromJSON("[1,2,3]"),
    fromJSON_path = function() fromJSON(path),
    fromJSON_lines = function() fromJSON(c("[1,", "2]")),
    fromJSON_connection = function() fromJSON(binary),
    fromJSON_flatten = function() fromJSON('[{"a":{"b":1}}]', flatten = TRUE),
    parse_json = function() parse_json("[1,2,3]"),
    parse_json_connection = function() parse_json(input),
    read_json = function() read_json(path),
    read_json_options = function() read_json(path, simplifyVector = TRUE, bigint_as_char = TRUE),
    stream_in_path = function() stream_in(path),
    stream_in_connection = function() stream_in(input),
    stream_in_page = function() stream_in(input, handler = identity),
    stream_in_handler = function() stream_in(path, handler = function(page) NULL),
    prettify = function() prettify("[1,2,3]"),
    minify = function() minify("[1, 2, 3]"),
    validate = function() validate("[1,2,3]"),
    fromTOML = function() fromTOML("a = 1"),
    readTOML = function() readTOML(toml),
    toTOML = function() toTOML(list(a = 1)),
    writeTOML = function() writeTOML(list(a = 2), toml),
    fromYAML = function() fromYAML("a: 1"),
    readYAML = function() readYAML(toml),
    toYAML = function() toYAML(list(a = 1)),
    writeYAML = function() writeYAML(list(a = 2), toml),
    unserializeJSON = function() unserializeJSON('{"type":"integer","attributes":{},"value":[1]}'),
    as_gzjson_raw = function() as_gzjson_raw(1:3),
    as_gzjson_b64 = function() as_gzjson_b64(1:3),
    parse_gzjson_raw = function() parse_gzjson_raw(memCompress("[1,2,3]", "gzip")),
    parse_gzjson_b64 = function() parse_gzjson_b64(base64_enc(memCompress("[1,2,3]", "gzip")))
  )
  for (name in names(calls)) {
    message_text <- tryCatch({
      calls[[name]]()
      NA_character_
    }, error = conditionMessage)
    if (is.na(message_text) || !grepl("cannot be used on this system", message_text, fixed = TRUE)) {
      stop(name, " did not report that glazelite is unavailable: ", message_text)
    }
  }
  stopifnot(identical(readLines(toml), "a = 1"))
  stopifnot(!called, !isOpen(output), identical(readLines(out), "original"),
            identical(readLines(input), "[1,2,3]"),
            startsWith(rawToChar(readBin(binary, "raw", 100L)), "[1,2,3]"))
  close(input)
  close(binary)
  close(output)
  # Functions that need no JSON code keep working.
  stopifnot(inherits(unbox(1L), "scalar"))
  nested <- data.frame(a = 1)
  nested$b <- data.frame(c = 2)
  stopifnot(identical(flatten(nested), data.frame(a = 1, b.c = 2)))
  stopifnot(identical(rbind_pages(list(data.frame(a = 1L), data.frame(a = 2L))), data.frame(a = 1:2)))
  stopifnot(identical(base64_enc("Hello"), "SGVsbG8="),
            identical(base64_dec("SGVsbG8="), charToRaw("Hello")),
            identical(base64url_enc(as.raw(c(251, 255))), "-_8"),
            identical(base64url_dec("-_8"), as.raw(c(251, 255))))
  stopifnot(identical(as.character(serializeJSON(1:3)),
                      '{"type":"integer","attributes":{},"value":[1,2,3]}'))
  unlink(c(path, out, toml))
}
