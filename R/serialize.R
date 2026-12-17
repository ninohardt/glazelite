#' Serialize R objects to JSON and back
#'
#' `serializeJSON()` writes an R object, with its type and all its
#' attributes, as JSON text in the format of `jsonlite::serializeJSON()`, and
#' `unserializeJSON()` rebuilds the object from such text. Unlike [toJSON()],
#' which writes the data in the way other programs expect it, this format
#' exists to store R objects and read them back in R.
#'
#' The text is the same, byte for byte, as that of jsonlite 2.0.0 with the
#' same arguments, and each package reads the text that the other writes.
#' Every node of the text is an object with the fields `type` (the result of
#' [typeof()], or `"S4"`, `"namespace"` or `"NULL"`), `attributes` (each
#' attribute as such a node) and `value`:
#'
#' * Logical, integer, double and character vectors are arrays. Missing and
#'   non-finite numbers are the strings `"NA"`, `"NaN"`, `"Inf"` and
#'   `"-Inf"`; missing logical values and strings are `null`.
#' * Complex numbers are strings such as `"1+2i"`, formatted with
#'   [prettyNum()] and `digits` significant digits.
#' * Raw vectors are base64 text, as [base64_enc()] writes it.
#' * Lists, pairlists and the parts of a function (its arguments and its
#'   body) are arrays of nodes. A function is restored with the global
#'   environment as its environment.
#' * Calls, symbols and expressions are the text of [deparse()].
#' * Built-in functions are base64 text of [serialize()].
#' * Environments are written without their contents and restored as new
#'   empty environments; a namespace is written by its name and restored
#'   with [getNamespace()]. External pointers are written as `{}` and
#'   restored as `NULL`.
#' * S4 objects are written as their slots and their class, and restored
#'   with [methods::new()]; the class must be defined when they are read.
#'
#' Numbers are rounded as by jsonlite: by default to 8 decimal digits, so
#' that most doubles do not come back exactly. Use `digits = I(17)` (17
#' significant digits) when the doubles must be restored exactly.
#' `digits = NA` writes 15 significant digits, as jsonlite does.
#'
#' Differences from jsonlite: all elements of an expression vector are
#' written (jsonlite writes only the first, and fails for an empty one);
#' complex numbers with `digits = NA` are written with 15 significant
#' digits (jsonlite fails); `unserializeJSON()` keeps the strings `"NA"`,
#' `"NaN"`, `"Inf"` and `"-Inf"` in character vectors (jsonlite reads them
#' as missing values when no other string is in the vector) and reads a
#' missing complex number as `NA_complex_` (jsonlite sometimes gives it the
#' imaginary part 0); and the result of `serializeJSON()` has the class of
#' [toJSON()]'s result.
#'
#' `serializeJSON()` needs no JSON reader and also works where
#' [glazelite_available()] is `FALSE`; `unserializeJSON()` does not.
#'
#' @param x An R object.
#' @param digits The number of decimal digits of doubles, or of significant
#'   digits if wrapped in [I()]; `NA` for 15 significant digits.
#' @param pretty `TRUE` to indent the text by two spaces per level, a number
#'   of spaces from 0 to 19, or a negative number for that many tabs.
#' @return `serializeJSON()`: a length-one character vector of class
#'   `c("glazelite_json", "json")`. `unserializeJSON()`: the R object.
#' @seealso [toJSON()] for JSON that other programs read; [serialize()] and
#'   [saveRDS()] for R's own binary format, which keeps more (for example
#'   the contents of environments).
#' @examplesIf glazelite_available()
#' json <- serializeJSON(data.frame(id = 1:2, day = as.Date(c("2026-01-31", NA))))
#' json
#' unserializeJSON(json)
#'
#' x <- list(pi = pi, f = factor(c("a", "b")), m = matrix(1:4, 2))
#' identical(unserializeJSON(serializeJSON(x, digits = I(17))), x)
#' serializeJSON(1:3, pretty = TRUE)
#' @export
serializeJSON <- function(x, digits = 8, pretty = FALSE) {
  if (length(digits) != 1L || !(is.numeric(digits) || is.na(digits))) {
    stop("digits must be one number or NA")
  }
  signif <- inherits(digits, "AsIs")
  digits <- if (is.na(digits)) NA_integer_ else as.integer(digits)
  indent <- .serialize_indent(pretty)
  tree <- .serialize_tree(x, digits)
  .as_json(.Call(glazelite_serialize_json, tree, digits, signif, indent))
}

#' @rdname serializeJSON
#' @param txt The JSON text that `serializeJSON()` writes: a string, a
#'   character vector whose elements are joined with newlines, or a
#'   connection.
#' @export
unserializeJSON <- function(txt) {
  if (inherits(txt, "connection")) txt <- .read_connection_text(txt)
  if (is.character(txt) && length(txt) != 1L) txt <- paste(txt, collapse = "\n")
  # The text must be a JSON object; anything else is not taken for a file
  # name or a URL, as fromJSON() would.
  if (!is.character(txt) || is.na(txt)) {
    stop("txt must be the JSON text that serializeJSON() writes")
  }
  first <- regexpr("[^ \t\r\n]", txt, useBytes = TRUE)
  if (substr(txt, first, first) != "{") {
    stop("txt must be the JSON text that serializeJSON() writes")
  }
  .unserialize_node(fromJSON(as.character(txt), simplifyVector = FALSE))
}

# Spaces per level (negative for tabs), or NA for compact text; as jsonlite.
.serialize_indent <- function(pretty) {
  if (isTRUE(pretty)) pretty <- 2L
  if (!is.numeric(pretty)) return(NA_integer_)
  if (length(pretty) != 1L || is.na(pretty) || abs(pretty) >= 20) {
    stop("pretty must be TRUE, FALSE or a number of spaces between -19 and 19")
  }
  as.integer(pretty)
}

# A string written as such, not as an array.
.scalar <- function(s) structure(list(enc2utf8(as.character(s))), class = "glazelite_scalar")

# Each node of the tree that the C++ writer turns into JSON: a named list is
# an object, an unnamed list an array of nodes, an atomic vector an array of
# its values (its attributes are ignored), NULL is {}. Atomic vectors are
# passed on as they are, without the copy that as.vector() would make.
.serialize_tree <- function(x, digits) {
  type <- typeof(x)
  if (type == "NULL" || identical(x, .s4_null)) return(list(type = .scalar("NULL")))
  if (type == "closure") x <- as.list(x)
  if (type == "environment" && isNamespace(x)) type <- "namespace"
  attrib <- attributes(x)
  if (isS4(x)) {
    type <- "S4"
    slots <- methods::slotNames(x)
    if (".Data" %in% slots) attrib[[".Data"]] <- x@.Data
    attrib <- attrib[slots]
    names(attrib) <- slots
  }
  nodes <- lapply(attrib, .serialize_tree, digits = digits)
  names(nodes) <- enc2utf8(as.character(names(attrib)))
  value <- switch(type,
    environment = NULL,
    externalptr = NULL,
    namespace = lapply(as.list(getNamespaceInfo(x, "spec")), .scalar),
    S4 = list(class = .scalar(class(x)), package = .s4_package(x)),
    raw = structure(list(as.vector(x, "raw")), class = "glazelite_base64"),
    logical = ,
    integer = ,
    double = x,
    character = enc2utf8(x),
    complex = enc2utf8(prettyNum(as.vector(x, "complex"), digits = if (is.na(digits)) 15L else digits)),
    list = ,
    closure = unname(lapply(unclass(x), .serialize_tree, digits = digits)),
    pairlist = unname(lapply(as.vector(x, "list"), .serialize_tree, digits = digits)),
    builtin = ,
    special = structure(list(serialize(unclass(x), NULL)), class = "glazelite_base64"),
    language = ,
    name = ,
    symbol = enc2utf8(deparse(unclass(x))),
    expression = enc2utf8(as.character(unlist(lapply(x, deparse), use.names = FALSE))),
    {
      # jsonlite's message. jsonlite writes the message as the value; the
      # value is skipped here, as the message says.
      warning("No encoding has been defined for objects with storage mode ",
              type, " and will be skipped.")
      NULL
    }
  )
  list(type = .scalar(type), attributes = nodes, value = value)
}

# How R stores a NULL slot of an S4 object.
.s4_null <- as.name("\001NULL\001")

.s4_package <- function(x) {
  package <- attr(class(x), "package")
  if (length(package) != 1L) {
    # As jsonlite: the field becomes {}.
    warning("Tried to use as.scalar on an object of length ", length(package), call. = FALSE)
    return(NULL)
  }
  .scalar(package)
}

.read_connection_text <- function(con) {
  if (!isOpen(con)) {
    open(con, "rb")
    on.exit(close(con))
  } else if (summary(con)$text == "text") {
    text <- paste(readLines(con, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
    return(text)
  }
  chunks <- list()
  repeat {
    chunk <- readBin(con, raw(), 1048576L)
    if (!length(chunk)) break
    chunks[[length(chunks) + 1L]] <- chunk
  }
  if (!length(chunks)) return("")
  text <- rawToChar(unlist(chunks, use.names = FALSE))
  Encoding(text) <- "UTF-8"
  text
}

# The values of a vector node, read without simplification: a list of
# scalars and NULLs. The strings "NA", "NaN", "Inf" and "-Inf" in numbers
# become those values before the list is combined, so that the other numbers
# keep every digit.
.unserialize_values <- function(value, type) {
  if (!is.list(value)) return(value)
  empty <- lengths(value) == 0L
  if (any(empty)) value[empty] <- list(NA)
  out <- unlist(value, use.names = FALSE)
  if (!is.character(out)) return(out)
  if (type == "complex") {
    # A missing complex number has missing parts: NA_complex_.
    missing <- is.na(out) | out == "NA"
    out[missing] <- "0"
    out <- as.complex(out)
    out[missing] <- NA_complex_
  } else if (type %in% c("logical", "integer", "double")) {
    text <- vapply(value, is.character, NA)
    strings <- unlist(value[text], use.names = FALSE)
    numbers <- unname(.special_numbers[strings])
    other <- !strings %in% names(.special_numbers)
    # Any other string becomes NA with R's warning, as in jsonlite.
    if (any(other)) numbers[other] <- as.numeric(strings[other])
    value[text] <- as.list(numbers)
    out <- unlist(value, use.names = FALSE)
  }
  out
}

.special_numbers <- c("NA" = NA_real_, "NaN" = NaN, "Inf" = Inf, "-Inf" = -Inf)

.unserialize_node <- function(node) {
  type <- node$type
  if (!is.character(type) || length(type) != 1L) {
    stop("txt is not the JSON text that serializeJSON() writes")
  }
  if (type == "NULL") return(NULL)
  value <- node$value
  if (type == "S4") {
    class_def <- tryCatch(methods::getClassDef(value$class, package = value$package),
      error = function(e) {
        stop(sprintf("Failed to load S4 class definition '%s' from '%s' (%s)",
                     value$class, value$package, conditionMessage(e)), call. = FALSE)
      })
    slots <- lapply(node$attributes, .unserialize_node)
    if (!length(class_def)) class_def <- value$class
    return(do.call(methods::new, c(Class = class_def, slots)))
  }
  # The switch() stands in the call: a variable cannot hold the empty symbol.
  parts <- c(list(.Data = switch(type,
    environment = new.env(parent = emptyenv()),
    namespace = getNamespace(value$name),
    externalptr = NULL,
    raw = base64_dec(value),
    logical = as.logical(.unserialize_values(value, type)),
    integer = as.integer(.unserialize_values(value, type)),
    double = as.double(.unserialize_values(value, type)),
    character = as.character(.unserialize_values(value, type)),
    complex = as.complex(.unserialize_values(value, type)),
    list = ,
    pairlist = ,
    closure = lapply(value, .unserialize_node),
    symbol = ,
    name = .unserialize_symbol(unlist(value)),
    expression = parse(text = as.character(unlist(value))),
    language = as.call(parse(text = as.character(unlist(value))))[[1]],
    builtin = ,
    special = unserialize(base64_dec(value)),
    stop("Switch falling through for encode.mode: ", type)
  )), lapply(node$attributes, .unserialize_node))
  if (identical(parts[[1]], substitute())) return(substitute())
  # An external pointer cannot be restored, and NULL cannot have attributes.
  if (type == "externalptr") return(NULL)
  out <- do.call("structure", parts, quote = TRUE)
  if (type == "closure") {
    fun <- as.function(out)
    environment(fun) <- globalenv()
    return(fun)
  }
  if (type == "pairlist") return(as.pairlist(out))
  if (inherits(out, "NativeSymbolInfo")) try(out <- .fix_native_symbol(out), silent = TRUE)
  out
}

# The empty symbol (a missing argument) for "", else the symbol.
.unserialize_symbol <- function(x) {
  if (missing(x) || !length(x) || nchar(x) == 0L) return(substitute())
  as.name(x)
}

# A NativeSymbolInfo points into the DLL of this session.
.fix_native_symbol <- function(symbol) {
  name <- if (is.null(symbol$package)) symbol$dll[["name"]] else symbol$package[["name"]]
  try(getNamespace(name), silent = TRUE)
  dll <- getLoadedDLLs()[[name]]
  current <- getNativeSymbolInfo(name = symbol$name, PACKAGE = dll, withRegistrationInfo = TRUE)
  symbol$address <- current$address
  symbol
}
