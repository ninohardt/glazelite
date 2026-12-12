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
  stop("this build has no JSON reader and writer, but GLAZELITE_REQUIRE_BACKEND is set")
}

if (available) {
  stopifnot(identical(as.character(toJSON(1:3)), "[1,2,3]"))
  stopifnot(identical(fromJSON("[1,2,3]"), 1:3))
} else {
  path <- tempfile(fileext = ".json")
  writeLines("[1,2,3]", path)
  out <- tempfile(fileext = ".json")
  calls <- list(
    toJSON = function() toJSON(1:3),
    write_json = function() write_json(1:3, out),
    stream_out_path = function() stream_out(data.frame(a = 1:2), out),
    stream_out_connection = function() stream_out(data.frame(a = 1:2), file(out)),
    fromJSON = function() fromJSON("[1,2,3]"),
    fromJSON_path = function() fromJSON(path),
    read_json = function() read_json(path),
    stream_in_path = function() stream_in(path),
    stream_in_connection = function() stream_in(file(path)),
    stream_in_handler = function() stream_in(path, handler = function(page) NULL),
    prettify = function() prettify("[1,2,3]"),
    minify = function() minify("[1, 2, 3]"),
    validate = function() validate("[1,2,3]")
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
  # Functions that need no JSON code keep working.
  stopifnot(inherits(unbox(1L), "scalar"))
  unlink(c(path, out))
}
