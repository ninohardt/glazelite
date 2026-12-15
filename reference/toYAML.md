# Write YAML

`toYAML()` converts an R object to YAML text and `writeYAML()` writes
that text to a file. An object means for YAML what it means for
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md):
a named list is a mapping, an unnamed list or a vector is a sequence, a
data frame is a sequence of mappings with one mapping for each row, a
matrix is a sequence of sequences, and a factor is written as its
labels.
[`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
reads the text back.

## Usage

``` r
toYAML(x, auto_unbox = TRUE, digits = NA)

writeYAML(x, path, ...)
```

## Arguments

- x:

  An R object: a list, a vector, a data frame, a matrix or `NULL`.

- auto_unbox:

  Whether a vector of length one is written as a single value and not as
  a sequence of one.

- digits:

  The number of decimal places for doubles, as in
  [`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md).
  `NA`, the default, writes the shortest text that reads back as the
  same number.

- path:

  Destination file path. The text is first written to a temporary file
  in the directory of `path` and moved into place once it is complete.

- ...:

  Arguments passed on to `toYAML()`.

## Value

`toYAML()` returns the YAML text as one string of class
`glazelite_yaml`, which prints as the text. `writeYAML()` returns the
path, invisibly.

## Details

The layout follows from the kind of each value and not from its size:

- A mapping is written as a block, with one `key: value` on each line.

- A sequence of single values, which is what a vector gives, is written
  on one line: `[1, 2, 3]`.

- Any other sequence is written as a block, with one `- item` on each
  line.

- A string is written on one line: as it is where every YAML reader
  takes the text for a string, and in double quotes with escapes
  otherwise.

Values:

- An integer is written as an integer and a double always with a decimal
  point or an exponent, so that each is read back as the type it had.
  `Inf`, `-Inf` and `NaN` are written as `.inf`, `-.inf` and `.nan`.

- `NA` and `NULL` are written as `null`, also in the rows of a data
  frame.

- A string is put in quotes when a reader could take it for something
  else. That holds for text such as `"yes"`, `"no"`, `"null"`, `"~"`,
  `"1e3"` and `"2026-12-14"`, which readers of YAML 1.1, among them the
  'yaml' package and 'PyYAML', turn into a logical value, a number or a
  date, and for every string that starts with a digit or holds `:` or
  `#`. The text therefore reads the same with those readers as with
  [`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md).

- A `Date` is written as a date (`2026-12-14`) and a `POSIXct` or
  `POSIXlt` as a date with a time in UTC (`2026-12-14T10:00:00Z`), to
  the microsecond, both without quotes. YAML 1.2 has no type for them,
  so
  [`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
  reads them back as strings; a reader of YAML 1.1 reads them as a date
  and a time.

YAML allows a key once in a mapping, so a name that occurs twice in a
list is an error. A member without a name in a list that has names is
written with the empty key `""`.

[`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
returns an object identical to `x` for vectors, matrices, data frames
and lists of them, with these exceptions, which are those of
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
and
[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md):
a `Date` or a time comes back as a string and a factor as strings; `NA`
as a member of a list comes back as `NULL`, a vector that holds nothing
but `NA` as a list of `NULL`, and a column that holds nothing but `NA`
as a logical one; an unnamed list of single values of one type is
written like a vector and comes back as that vector, and one of mappings
with single values as a data frame; the names of a vector and the class
of [`I()`](https://rdrr.io/r/base/AsIs.html) are not kept; row names are
written as the column `_row` and come back as that column; a data frame
without rows and an empty vector come back as an empty list. Read with
`simplifyVector = FALSE`, a list of lists, strings, numbers, logical
values and `NULL` comes back identical.

Two limits come from the reader.
[`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
reads sequences and mappings 64 levels deep, and an object that is
nested deeper is an error in `toYAML()`. YAML allows 1024 characters in
a key; a longer name is written all the same and
[`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
reads it, but other YAML readers may refuse the text.

With `auto_unbox = TRUE`, the default, a vector of length one is written
as a single value. This differs from
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md),
whose default writes it as an array of one, because a YAML file mostly
holds single values. Wrap a vector in
[`I()`](https://rdrr.io/r/base/AsIs.html) to write it as a sequence
whatever its length. With `auto_unbox = FALSE` every vector is a
sequence unless it is marked with
[`unbox()`](https://ninohardt.github.io/glazelite/reference/unbox.md).

## See also

[`fromYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
and
[`readYAML()`](https://ninohardt.github.io/glazelite/reference/fromYAML.md)
to read YAML.

## Examples

``` r
if (glazelite_available()) {
  config <- list(
    title = "Example",
    answer = "yes",
    server = list(host = "localhost", ports = c(8001L, 8002L)),
    users = data.frame(name = c("Ann", "Bob"), admin = c(TRUE, FALSE))
  )
  yaml <- toYAML(config)
  yaml
  identical(fromYAML(yaml), config)
}
#> [1] TRUE
```
