# Convert an R object to JSON text

This function returns one R string, so it retains R's string-size limit.
Use
[`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md)
for large output.

## Usage

``` r
toJSON(
  x,
  dataframe = c("rows", "columns", "values"),
  matrix = c("rowmajor", "columnmajor"),
  Date = c("ISO8601", "epoch"),
  POSIXt = c("string", "ISO8601", "epoch", "mongo"),
  factor = c("string", "integer"),
  complex = c("string", "list"),
  raw = c("base64", "hex", "mongo", "int", "js"),
  null = c("list", "null"),
  na = c("null", "string"),
  auto_unbox = FALSE,
  digits = NA,
  pretty = FALSE,
  force = FALSE,
  ...
)
```

## Arguments

- x:

  An atomic vector, array, list, or data frame. Array dimensions are
  written in their existing order, including dimensions of length one or
  zero; the elements of a list matrix or array are written as values. As
  in jsonlite, dates, factors written as labels and date-times written
  as text are written as plain vectors even if they have dimensions.
  Data frames may contain matrix, array, list, and data-frame columns; a
  row of an array column is its slice. A time series (`ts`, `mts`) is
  written as its values or its matrix, as in jsonlite. A
  `bit64::integer64` vector is written as exact integers;
  [`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
  reads integers beyond R's integer range as doubles, which hold them
  exactly only up to 2^53. Complex and raw vectors, functions, and
  `hms`, `blob`, `ITime` and other `vctrs` vectors are written as
  jsonlite writes them; see also `force`.

- dataframe:

  Data frame layout: rows, columns, or values.

- matrix:

  Write matrices and arrays row by row (`"rowmajor"`, the default) or
  column by column (`"columnmajor"`); this also applies to matrix
  columns of data frames written as columns.

- Date:

  Encode `Date` objects as ISO 8601 strings such as `"2026-01-31"`
  (`"ISO8601"`, the default) or as the number of days since 1970-01-01
  (`"epoch"`).

- POSIXt:

  Encode date-times as strings in the format R prints them (`"string"`,
  the default), as ISO 8601 strings (`"ISO8601"`), as milliseconds since
  1970-01-01 UTC (`"epoch"`), or as MongoDB-style objects such as
  `{"$date": 1767323045000}` (`"mongo"`).

- factor:

  Encode factors as level labels (`"string"`, the default) or integer
  level indices (`"integer"`).

- complex:

  Encode complex numbers as strings such as `"1+2i"` (`"string"`, the
  default) or as an object of real and imaginary parts (`"list"`). The
  strings have as many significant digits as `digits`, or 15 for the
  default, `digits = NA` (with which jsonlite fails).

- raw:

  Encode raw vectors as a base64 string (`"base64"`, the default), as
  hexadecimal strings (`"hex"`), as a MongoDB binary object (`"mongo"`),
  as integers (`"int"`), or as a JavaScript `Uint8Array` expression
  (`"js"`, which is not JSON). As in jsonlite, a raw column of a data
  frame written as rows or values is written as hexadecimal strings.

- null:

  Encode `NULL` as an empty object,
  [`{}`](https://rdrr.io/r/base/Paren.html) (`"list"`, the default), or
  as JSON `null` (`"null"`).

- na:

  Encode missing values as JSON `null` (`"null"`) or as strings such as
  `"NA"` (`"string"`). When `na` is not given, missing and non-finite
  numbers are `null`, other missing values are as in jsonlite, and
  missing fields are left out of data frame rows.

- auto_unbox:

  Whether length-one atomic vectors become scalars. Use
  [`unbox()`](https://ninohardt.github.io/glazelite/reference/unbox.md)
  to mark individual values instead.

- digits:

  `NA` (the default) writes every number as the shortest text that reads
  back to the same value. A number gives the maximum number of decimal
  digits, and a number wrapped in
  [`I()`](https://rdrr.io/r/base/AsIs.html) the number of significant
  digits (at most 17); both round as jsonlite does.

- pretty:

  Whether to indent the output: `TRUE` for two spaces per level, or the
  number of spaces. Pretty file output ends with a newline.

- force:

  Write objects that jsonlite writes only with `force = TRUE`: an S4
  object as the list of its slots, an environment as
  [`{}`](https://rdrr.io/r/base/Paren.html), and a vector of an unknown
  class as its data. Without it, these give an error. jsonlite writes an
  integer vector of an unknown class as
  [`{}`](https://rdrr.io/r/base/Paren.html), and glazelite writes its
  numbers.

- ...:

  Further options, as in jsonlite:

  - `always_decimal`: whether finite doubles keep a decimal point or
    exponent, which tells them from integers.

  - `UTC`: whether date-times are converted to UTC. With
    `POSIXt = "ISO8601"` the strings then end in `Z`.

  - `rownames`: whether row names of data frames are written, as a
    `_row` field. The default, `NULL`, writes character row names unless
    they are all digits, and not automatic ones. If a column is itself
    named `_row`, the row names are written in its place, as in
    jsonlite, and a warning is given; rename the column or set
    `rownames = FALSE` to keep it.

  - `keep_vec_names`: whether a named atomic vector is written as an
    object of scalars. As in jsonlite, a message says so.

  - `json_verbatim`: whether a string of class `json` is inserted as
    JSON text, unchecked, in place of a JSON string.

  - `use_signif`: whether `digits` counts significant digits; the
    default is `TRUE` for a number wrapped in
    [`I()`](https://rdrr.io/r/base/AsIs.html).

  - `time_format`: a
    [`strftime()`](https://rdrr.io/r/base/strptime.html) format for
    date-times written as strings, in place of the default for `POSIXt`.

  - `fun`: write functions as their source lines (`"source"`, the
    default) or as a list (`"list"`).

  - `hms`: write `hms` times as strings (`"string"`, the default) or as
    seconds (`"secs"`).

  - `no_dots`: whether dots in keys are replaced by underscores.

## Value

A length-one character vector of class `c("glazelite_json", "json")`. It
prints as plain JSON text; use
[`as.character()`](https://rdrr.io/r/base/character.html) to drop the
class.

## Details

The arguments and the output follow
[`jsonlite::toJSON()`](https://rdrr.io/pkg/jsonlite/man/fromJSON.html),
also for the arguments that jsonlite takes from `...`. Two defaults
differ: numbers keep full precision unless `digits` is set, and when
`na` is not given, missing and non-finite numbers are written as `null`
(jsonlite writes the strings `"NA"`, `"NaN"`, `"Inf"` and `"-Inf"`).
With `na` given, the output is that of jsonlite with the same `na`.
Names in `...` that are not listed here are ignored, as in jsonlite.

Where names repeat in a list or data frame, the keys are made unique as
jsonlite does, with
[`make.unique()`](https://rdrr.io/r/base/make.unique.html) (`"a"`,
`"a.1"`); an element without a name is keyed by its position.

## See also

[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md)
for the reverse conversion,
[`write_json()`](https://ninohardt.github.io/glazelite/reference/write_json.md)
to write to a file.

## Examples

``` r
toJSON(c(1.5, NA, 3))
#> [1.5,null,3]
toJSON(c(1.5, NA, 3), na = "string")
#> [1.5,"NA",3]
toJSON(list(id = 1L, tags = c("a", "b")), auto_unbox = TRUE)
#> {"id":1,"tags":["a","b"]}
toJSON(matrix(1:6, nrow = 2))
#> [[1,3,5],[2,4,6]]
toJSON(matrix(1:6, nrow = 2), matrix = "columnmajor")
#> [[1,2],[3,4],[5,6]]
toJSON(pi, digits = 3)
#> [3.142]
toJSON(c(a = 1, b = 2), keep_vec_names = TRUE)
#> Input to asJSON(keep_vec_names=TRUE) is a named vector. In a future version of jsonlite, this option will not be supported, and named vectors will be translated into arrays instead of objects. If you want JSON object output, please use a named list instead. See ?toJSON.
#> {"a":1,"b":2}
toJSON(as.raw(c(1, 2, 255)))
#> ["AQL/"]
toJSON(1+2i, digits = 3)
#> ["1+2i"]

df <- data.frame(id = 1:2, group = factor(c("a", "b")),
                 day = as.Date(c("2026-01-31", NA)))
toJSON(df)
#> [{"id":1,"group":"a","day":"2026-01-31"},{"id":2,"group":"b"}]
toJSON(df, dataframe = "columns", factor = "integer", Date = "epoch")
#> {"id":[1,2],"group":[1,2],"day":[20484,null]}
toJSON(df, pretty = TRUE)
#> [
#>   {
#>     "id": 1,
#>     "group": "a",
#>     "day": "2026-01-31"
#>   },
#>   {
#>     "id": 2,
#>     "group": "b"
#>   }
#> ]
```
