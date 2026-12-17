# Parse JSON text with Glaze

JSON objects become named lists, arrays become lists or, when
simplified, atomic vectors, matrices and data frames. JSON `null`
becomes `NULL`, or `NA` inside a simplified vector, matrix or data
frame. `fromJSON()` takes JSON text, a file, a URL or a connection, and
simplifies by default; `parse_json()` takes JSON text or a connection,
and does not simplify by default. The arguments are those of jsonlite.

## Usage

``` r
fromJSON(
  txt,
  simplifyVector = TRUE,
  simplifyDataFrame = simplifyVector,
  simplifyMatrix = simplifyVector,
  flatten = FALSE,
  ...
)

parse_json(json, simplifyVector = FALSE, ...)
```

## Arguments

- txt:

  A JSON string, a character vector of lines, a connection, a URL or a
  file path; see the section Input.

- simplifyVector:

  Simplify arrays of scalar values to atomic vectors.

- simplifyDataFrame:

  Simplify arrays of records to data frames.

- simplifyMatrix:

  Simplify regular arrays of arrays to matrices and higher-dimensional
  arrays. Has no effect unless `simplifyVector` is also `TRUE`.

- flatten:

  Whether data frame columns of data frames are flattened, as by
  [`flatten()`](https://ninohardt.github.io/glazelite/reference/flatten.md).
  Has no effect unless `simplifyDataFrame` is `TRUE`.

- ...:

  Further arguments, by name:

  - `bigint_as_char`: `TRUE` to read large integers as strings; see the
    section Large integers. The default is `FALSE`.

  - `nestedDataFrame`: in a data frame, whether a field that holds
    objects becomes a data frame column, as in jsonlite (`TRUE`, the
    default), or, if `FALSE`, a list column of named lists. Has no
    effect unless `simplifyDataFrame` is in effect. jsonlite has no such
    argument.

  - `simplifyDate`, `homoList` and `simplifySubMatrix`, arguments of
    jsonlite's internal simplification, are accepted and ignored, and
    `columnmajor = TRUE` is an error. `unicode` and `validate`, which
    jsonlite no longer uses, give a message.

  As in jsonlite, any other argument is an error when some
  simplification is on, and is ignored when all simplification is off.
  For `simplifyDataFrame` and `simplifyMatrix`, the default of
  `parse_json()` and
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
  is `simplifyVector`.

- json:

  A JSON string, a character vector of lines, or a connection.

## Value

An R object: a named list for a JSON object; a list, atomic vector,
matrix, array or data frame for a JSON array; a length-one vector for a
JSON scalar; and `NULL` for JSON `null`.

## Input

As in jsonlite, `txt` may be

- a JSON string;

- a character vector, such as lines read from a file or the output of a
  command: its elements are joined with line breaks;

- a connection, which is read to its end (and opened and closed again if
  it is not open); the bytes are taken to be UTF-8;

- a URL starting with `http://` or `https://`, which is read with
  [`base::url()`](https://rdrr.io/r/base/connections.html);

- a file path, which is read as by
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md).

A single string is taken as a URL or a file path only if it is shorter
than 2084 bytes and is not valid JSON, so that `fromJSON("1")` gives
`1L` even where a file named `1` exists. Text, a file or a connection
that starts with a UTF-8 byte-order mark gives a warning and is read
without it, as in jsonlite; a compressed file is decompressed.
`parse_json()` reads no URL or file; give it a connection, such as
`file(path)`.

## Simplification

With `simplifyVector = TRUE`, an array whose elements are all strings,
all booleans or all numbers (apart from `null`) becomes a character,
logical, integer or double vector. Numbers without a decimal point or a
negative exponent become integers when they fit R's integer range. For
example, `1e2` becomes `100L`, while `1.0` and `100e-2` are doubles. A
single double makes the entire numeric vector a double vector. Arrays
that mix these types, contain objects, or contain only `null` stay
lists.

With `simplifyMatrix = TRUE`, arrays of equally long arrays of scalars
of one type become a matrix, with one row per inner array. Deeper
regular nestings become arrays of three or more dimensions. This
reverses what
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
writes for a matrix or an array. Has no effect unless `simplifyVector`
is also `TRUE`.

With `simplifyDataFrame = TRUE`, an array of objects becomes a data
frame with one row per object, as in jsonlite. A field that holds
scalars of one type becomes a vector, with `NA` where a record has
`null` or lacks the field. A field that holds arrays becomes a list
column, and a field that holds objects becomes a data frame column. A
field that holds objects next to other values, or objects that cannot
form a data frame, also becomes a list column. List columns have `NULL`
for `null` and for missing fields; if all their other values are atomic
vectors, or all are data frames, an empty array is an empty vector or
data frame of that kind. Arrays of objects in which a field holds
scalars of different types stay lists of records. As in jsonlite, the
values in a data frame are simplified as if `simplifyVector` were
`TRUE`, also where it is `FALSE`.

A data frame column has one column for every key that occurs in the
field's objects. That suits objects with the same few keys in every
record. Where the keys are data, such as an object that maps identifiers
to values, there is a column for every identifier, mostly filled with
`NA`, and the result can be many times larger than the JSON text. Use
`nestedDataFrame = FALSE` for such input: a field that holds objects is
then a list column with one named list per record. With
`flatten = TRUE`, data frame columns are replaced by their columns, as
[`flatten()`](https://ninohardt.github.io/glazelite/reference/flatten.md)
does.

As in jsonlite, a field named `_row` that holds strings, numbers or
booleans gives the row names of the data frame instead of a column. This
is how
[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
writes row names, so a data frame with row names comes back with them.
Numbers are truncated to integers, a missing name becomes `"NA_1"`,
`"NA_2"`, and so on, and duplicated names give a warning and are made
unique with [`make.unique()`](https://rdrr.io/r/base/make.unique.html)
(strings) or replaced by the row numbers.

## Large integers

Integers beyond R's integer range are read as doubles, which hold them
exactly only up to 2^53. With `bigint_as_char = TRUE`, an integer that
is written without a fraction or an exponent, whose magnitude is greater
than 2^53 and fits a signed 64-bit integer, is read as a string with its
digits, as in jsonlite. Where such a string is part of a vector, a
matrix or a data frame column of numbers, that vector or column becomes
a character vector, as in jsonlite: whole numbers in R's integer range
are written as integers, other numbers as
[`as.character()`](https://rdrr.io/r/base/character.html) writes
doubles. The large integer still counts as a number when an array or a
field also holds strings: `[9007199254740993, "a"]` mixes numbers and
strings and stays a list, as every such array does here, where jsonlite
returns a character vector. Numbers beyond the range of a double, such
as `1e400` or `1e-400`, are read as `Inf`, `-Inf` or 0, as in jsonlite.

## See also

[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
for the reverse conversion,
[`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
to parse a file,
[`flatten()`](https://ninohardt.github.io/glazelite/reference/flatten.md)
and
[`rbind_pages()`](https://ninohardt.github.io/glazelite/reference/rbind_pages.md)
for the data frames.

## Examples

``` r
fromJSON('{"id": 1, "tags": ["a", "b"], "ok": true}')
#> $id
#> [1] 1
#> 
#> $tags
#> [1] "a" "b"
#> 
#> $ok
#> [1] TRUE
#> 
fromJSON('[1, 2.5, null]')
#> [1] 1.0 2.5  NA
fromJSON('[[1, 2, 3], [4, 5, 6]]')
#>      [,1] [,2] [,3]
#> [1,]    1    2    3
#> [2,]    4    5    6
fromJSON('[{"id": 1, "name": "A"}, {"id": 2, "name": "B"}]')
#>   id name
#> 1  1    A
#> 2  2    B
str(fromJSON('[{"id": 1, "tags": ["a", "b"], "at": {"x": 0.5, "y": 2}},
              {"id": 2, "tags": [], "at": {"x": 1.5}}]'))
#> 'data.frame':    2 obs. of  3 variables:
#>  $ id  : int  1 2
#>  $ tags:List of 2
#>   ..$ : chr  "a" "b"
#>   ..$ : chr 
#>  $ at  :'data.frame':    2 obs. of  2 variables:
#>   ..$ x: num  0.5 1.5
#>   ..$ y: int  2 NA
fromJSON('[{"id": 1}, {"id": 2}]', simplifyDataFrame = FALSE)
#> [[1]]
#> [[1]]$id
#> [1] 1
#> 
#> 
#> [[2]]
#> [[2]]$id
#> [1] 2
#> 
#> 

# Lines of text are joined
fromJSON(c("[1,", "2]"))
#> [1] 1 2

# Nested data frames, as they are or flattened
points <- '[{"id": 1, "at": {"x": 0.5, "y": 2}}, {"id": 2, "at": {"x": 1.5}}]'
str(fromJSON(points))
#> 'data.frame':    2 obs. of  2 variables:
#>  $ id: int  1 2
#>  $ at:'data.frame':  2 obs. of  2 variables:
#>   ..$ x: num  0.5 1.5
#>   ..$ y: int  2 NA
fromJSON(points, flatten = TRUE)
#>   id at.x at.y
#> 1  1  0.5    2
#> 2  2  1.5   NA

# Objects whose keys are data: one column per key, or one list per record
by_name <- '[{"id": 1, "score": {"ann": 3}}, {"id": 2, "score": {"bob": 5}}]'
fromJSON(by_name)$score
#>   ann bob
#> 1   3  NA
#> 2  NA   5
fromJSON(by_name, nestedDataFrame = FALSE)$score
#> [[1]]
#> [[1]]$ann
#> [1] 3
#> 
#> 
#> [[2]]
#> [[2]]$bob
#> [1] 5
#> 
#> 

# Integers beyond 2^53
fromJSON('[1, 9007199254740993]')
#> [1] 1.000000e+00 9.007199e+15
fromJSON('[1, 9007199254740993]', bigint_as_char = TRUE)
#> [1] "1"                "9007199254740993"

# parse_json() does not simplify unless asked to
parse_json('{"id": 1, "tags": ["a", "b"]}')
#> $id
#> [1] 1
#> 
#> $tags
#> $tags[[1]]
#> [1] "a"
#> 
#> $tags[[2]]
#> [1] "b"
#> 
#> 
parse_json('{"id": 1, "tags": ["a", "b"]}', simplifyVector = TRUE)
#> $id
#> [1] 1
#> 
#> $tags
#> [1] "a" "b"
#> 
```
