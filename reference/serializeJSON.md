# Serialize R objects to JSON and back

`serializeJSON()` writes an R object, with its type and all its
attributes, as JSON text in the format of
[`jsonlite::serializeJSON()`](https://rdrr.io/pkg/jsonlite/man/serializeJSON.html),
and `unserializeJSON()` rebuilds the object from such text. Unlike
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md),
which writes the data in the way other programs expect it, this format
exists to store R objects and read them back in R.

## Usage

``` r
serializeJSON(x, digits = 8, pretty = FALSE)

unserializeJSON(txt)
```

## Arguments

- x:

  An R object.

- digits:

  The number of decimal digits of doubles, or of significant digits if
  wrapped in [`I()`](https://rdrr.io/r/base/AsIs.html); `NA` for 15
  significant digits.

- pretty:

  `TRUE` to indent the text by two spaces per level, a number of spaces
  from 0 to 19, or a negative number for that many tabs.

- txt:

  The JSON text that `serializeJSON()` writes: a string, a character
  vector whose elements are joined with newlines, or a connection.

## Value

`serializeJSON()`: a length-one character vector of class
`c("glazelite_json", "json")`. `unserializeJSON()`: the R object.

## Details

The text is the same, byte for byte, as that of jsonlite 2.0.0 with the
same arguments, and each package reads the text that the other writes.
Every node of the text is an object with the fields `type` (the result
of [`typeof()`](https://rdrr.io/r/base/typeof.html), or `"S4"`,
`"namespace"` or `"NULL"`), `attributes` (each attribute as such a node)
and `value`:

- Logical, integer, double and character vectors are arrays. Missing and
  non-finite numbers are the strings `"NA"`, `"NaN"`, `"Inf"` and
  `"-Inf"`; missing logical values and strings are `null`.

- Complex numbers are strings such as `"1+2i"`, formatted with
  [`prettyNum()`](https://rdrr.io/r/base/formatc.html) and `digits`
  significant digits.

- Raw vectors are base64 text, as
  [`base64_enc()`](https://ninohardt.github.io/glazelite/reference/base64_enc.md)
  writes it.

- Lists, pairlists and the parts of a function (its arguments and its
  body) are arrays of nodes. A function is restored with the global
  environment as its environment.

- Calls, symbols and expressions are the text of
  [`deparse()`](https://rdrr.io/r/base/deparse.html).

- Built-in functions are base64 text of
  [`serialize()`](https://rdrr.io/r/base/serialize.html).

- Environments are written without their contents and restored as new
  empty environments; a namespace is written by its name and restored
  with [`getNamespace()`](https://rdrr.io/r/base/ns-reflect.html).
  External pointers are written as
  [`{}`](https://rdrr.io/r/base/Paren.html) and restored as `NULL`.

- S4 objects are written as their slots and their class, and restored
  with [`methods::new()`](https://rdrr.io/r/methods/new.html); the class
  must be defined when they are read.

Numbers are rounded as by jsonlite: by default to 8 decimal digits, so
that most doubles do not come back exactly. Use `digits = I(17)` (17
significant digits) when the doubles must be restored exactly.
`digits = NA` writes 15 significant digits, as jsonlite does.

Differences from jsonlite: all elements of an expression vector are
written (jsonlite writes only the first, and fails for an empty one);
complex numbers with `digits = NA` are written with 15 significant
digits (jsonlite fails); `unserializeJSON()` keeps the strings `"NA"`,
`"NaN"`, `"Inf"` and `"-Inf"` in character vectors (jsonlite reads them
as missing values when no other string is in the vector) and reads a
missing complex number as `NA_complex_` (jsonlite sometimes gives it the
imaginary part 0); and the result of `serializeJSON()` has the class of
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)'s
result.

`serializeJSON()` needs no JSON reader and also works where
[`glazelite_available()`](https://ninohardt.github.io/glazelite/reference/glazelite_available.md)
is `FALSE`; `unserializeJSON()` does not.

## See also

[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
for JSON that other programs read;
[`serialize()`](https://rdrr.io/r/base/serialize.html) and
[`saveRDS()`](https://rdrr.io/r/base/readRDS.html) for R's own binary
format, which keeps more (for example the contents of environments).

## Examples

``` r
json <- serializeJSON(data.frame(id = 1:2, day = as.Date(c("2026-01-31", NA))))
json
#> {"type":"list","attributes":{"names":{"type":"character","attributes":{},"value":["id","day"]},"class":{"type":"character","attributes":{},"value":["data.frame"]},"row.names":{"type":"integer","attributes":{},"value":[1,2]}},"value":[{"type":"integer","attributes":{},"value":[1,2]},{"type":"double","attributes":{"class":{"type":"character","attributes":{},"value":["Date"]}},"value":[20484,"NA"]}]}
unserializeJSON(json)
#>   id        day
#> 1  1 2026-01-31
#> 2  2       <NA>

x <- list(pi = pi, f = factor(c("a", "b")), m = matrix(1:4, 2))
identical(unserializeJSON(serializeJSON(x, digits = I(17))), x)
#> [1] TRUE
serializeJSON(1:3, pretty = TRUE)
#> {
#>   "type": "integer",
#>   "attributes": {},
#>   "value": [1, 2, 3]
#> }
```
