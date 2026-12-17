#' glazelite: Fast JSON, Plus TOML and YAML, with the Glaze C++ Library
#'
#' glazelite brings the header-only C++ library
#' [Glaze](https://github.com/stephenberry/glaze) by Stephen Berry to R. Its
#' focus is JSON, for which it offers the functions and arguments of
#' 'jsonlite', so that it can replace 'jsonlite' in existing code;
#' `vignette("from-jsonlite", package = "glazelite")` lists the differences.
#' TOML and YAML are the first of the other formats that Glaze supports
#' (`vignette("toml-yaml", package = "glazelite")`):
#'
#' * [toJSON()] and [fromJSON()] convert between R objects and JSON text.
#' * [write_json()] and [read_json()] work directly on files. Writing is
#'   incremental, so a document may be larger than a single R string.
#' * [stream_out()] and [stream_in()] write and read newline-delimited JSON
#'   (NDJSON) in batches.
#' * [prettify()], [minify()] and [validate()] reformat and check JSON text,
#'   and [unbox()] marks single values that are written as scalars.
#' * [serializeJSON()] and [unserializeJSON()] store R objects with all
#'   their attributes as JSON, [base64_enc()] and its relatives encode binary
#'   data, and [as_gzjson_raw()] and its relatives compress JSON, all as in
#'   jsonlite.
#' * [fromTOML()], [toTOML()], [fromYAML()] and [toYAML()] read and write
#'   TOML and YAML text with the same rules, and [readTOML()], [writeTOML()],
#'   [readYAML()] and [writeYAML()] work on files.
#'
#' @section Credits:
#' glazelite builds its direct-to-R JSON reader and writer on the number
#' formatting, number parsing, UTF-8 validation, escape and JSON formatting
#' routines of Glaze, which is bundled with the package under the MIT license.
#' Glaze in turn includes code from the 'fast_float', 'zmij' and 'xxh64'
#' projects. See the file `COPYRIGHTS` in the installed package for details.
#'
#' @section Systems where glazelite cannot run:
#' Glaze needs a C++23 compiler and a C++ standard library with the C++20
#' concepts. Where the package is built without them, it installs but cannot
#' read or write JSON, TOML or YAML; see [glazelite_available()].
#'
#' @keywords internal
#' @useDynLib glazelite, .registration = TRUE
"_PACKAGE"

#' Is glazelite usable on this system?
#'
#' glazelite is built on the 'Glaze' C++ library, which needs a C++23
#' compiler and a C++ standard library that provides the C++20 concepts. Some
#' build systems do not have them: the binary packages that CRAN builds for
#' Intel Macs use the macOS 11 SDK, whose standard library is too old, and a
#' compiler can be too old to accept the option with which R selects C++23.
#' On such a system the package still installs, so that packages and scripts
#' that merely mention it keep working, but it contains no reader or writer
#' for JSON, TOML or YAML. Every function that needs them, such as [toJSON()]
#' and [fromJSON()], then stops with an error that says so, and a message is shown
#' when the package is attached.
#'
#' Use this function to choose another JSON package where glazelite cannot
#' run. Installing glazelite from source with a current compiler toolchain
#' (for example a recent Xcode on macOS) gives a working package.
#'
#' @return `TRUE` if the package can read and write, `FALSE` if it was built
#'   without that ability.
#' @examples
#' glazelite_available()
#'
#' if (glazelite_available()) {
#'   toJSON(1:3)
#' }
#' @export
glazelite_available <- function() {
  .Call(glazelite_has_backend)
}

.onAttach <- function(libname, pkgname) {
  if (!glazelite_available()) {
    packageStartupMessage(
      "glazelite cannot read or write JSON, TOML or YAML on this system: it ",
      "was built with ",
      "a C++ compiler or standard library that is too old. ",
      "See ?glazelite_available."
    )
  }
}
