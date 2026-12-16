# Write TOML

`toTOML()` converts an R object to TOML text and `writeTOML()` writes
that text to a file. An object means for TOML what it means for
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md):
a named list is a table, an unnamed list or a vector is an array, a data
frame is an array of tables with one table for each row, a matrix is an
array of arrays, and a factor is written as its labels.
[`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
reads the text back.

## Usage

``` r
toTOML(x, auto_unbox = TRUE, digits = NA, layout = c("ordered", "sections"))

writeTOML(x, path, ...)
```

## Arguments

- x:

  A named list.

- auto_unbox:

  Whether a vector of length one is written as a single value and not as
  an array of one.

- digits:

  The number of decimal places for doubles, as in
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md).
  `NA`, the default, writes the shortest text that reads back as the
  same number.

- layout:

  `"ordered"` to keep the order of the members of a list, or
  `"sections"` to write every table as a section, with the plain values
  of each table before its sections. See the details.

- path:

  Destination file path. The text is first written to a temporary file
  in the directory of `path` and moved into place once it is complete.

- ...:

  Arguments passed on to `toTOML()`.

## Value

`toTOML()` returns the TOML text as one string of class
`glazelite_toml`, which prints as the text. `writeTOML()` returns the
path, invisibly.

## Details

The top level of a TOML document is a table, so `x` must be a named
list. A data frame is given a name by putting it in one:
`list(people = df)`. TOML allows a key once in a table, so a name that
occurs twice in a list is an error. A member without a name is written
with the empty key `""`.

Values:

- An integer is written as a TOML integer and a double as a float,
  always with a decimal point or an exponent, so that each is read back
  as the type it had. `Inf`, `-Inf` and `NaN` are written as `inf`,
  `-inf` and `nan`.

- A `Date` is written as a date and a `POSIXct` or `POSIXlt` as a date
  with a time in UTC, to the microsecond.

- A string is written in double quotes with the escapes of the format.

TOML has no missing value. A cell of a data frame that is `NA` is left
out of its row, as
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
leaves it out, and
[`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
reads it back as missing. So is a cell of a list column that is `NULL`
or a single `NA`, and a cell of a factor whose level is `NA` (made with
[`addNA()`](https://rdrr.io/r/base/factor.html)). `NaN` is written as
`nan`. `NA` or `NULL` anywhere else is an error that names the member,
also an `NA` inside a longer vector in a list column.

A member of a list that is a table, or an array of tables, can be
written as a section (`[name]` or `[[name]]`). TOML has no place for a
plain value after a section, so a list in which a plain value follows a
table cannot be written with sections in its order. `layout` says which
of the two gives way:

- `"ordered"`, the default, keeps the order of the members, so that
  [`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
  returns them in that order. A table is a section where no plain value
  follows it in its list. A table that a plain value follows is written
  with dotted keys (`name.key = value`), and such an array of tables as
  an array of inline tables.

- `"sections"` writes every table and every array of tables as a
  section. In each table the plain values are written first and the
  sections after them, each group in its order.
  [`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
  returns the same values, the plain ones before the tables.

The two give the same text for a list whose plain values come before its
tables, as in a file that was read with
[`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
and had no dotted keys or inline tables.

With `layout = "ordered"`,
[`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
returns an object identical to `x` for lists of vectors, matrices, data
frames, dates and times in UTC, with these exceptions, which are those
of
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
and
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md):
a factor comes back as strings and a time in another time zone as the
same instant in UTC; an unnamed list of single values of one type is
written like a vector and comes back as that vector, and one of tables
with single values as a data frame; the names of a vector and the class
of [`I()`](https://rdrr.io/r/base/AsIs.html) are not kept; row names are
written as the column `_row` and come back as that column; a data frame
without rows and an empty vector come back as an empty list; a column
that is missing in every row is gone, and a column that is missing in
the first row moves behind the others.

With `auto_unbox = TRUE`, the default, a vector of length one is written
as a single value. This differs from
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md),
whose default writes it as an array of one, because a TOML file mostly
holds single values. Wrap a vector in
[`I()`](https://rdrr.io/r/base/AsIs.html) to write it as an array
whatever its length. With `auto_unbox = FALSE` every vector is an array
unless it is marked with
[`unbox()`](https://ninohardt.github.io/glazelite/reference/unbox.md).

## See also

[`fromTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
and
[`readTOML()`](https://ninohardt.github.io/glazelite/reference/fromTOML.md)
to read TOML.

## Examples

``` r
if (glazelite_available()) {
  config <- list(
    title = "Example",
    released = as.Date("2026-12-14"),
    server = list(host = "localhost", ports = c(8001L, 8002L)),
    user = data.frame(name = c("Ann", "Bob"), admin = c(TRUE, FALSE))
  )
  toml <- toTOML(config)
  toml
  identical(fromTOML(toml), config)
}
#> [1] TRUE
```
