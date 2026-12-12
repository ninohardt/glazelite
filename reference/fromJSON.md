# Parse JSON text with Glaze

JSON objects become named lists, arrays become lists or, when
simplified, atomic vectors, matrices and data frames. JSON `null`
becomes `NULL`, or `NA` inside a simplified vector, matrix or data
frame.

## Usage

``` r
fromJSON(
  txt,
  simplifyVector = TRUE,
  simplifyDataFrame = simplifyVector,
  simplifyMatrix = simplifyVector,
  nestedDataFrame = TRUE
)
```

## Arguments

- txt:

  A length-one JSON string. If it names an existing file, that file is
  read with
  [`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md).

- simplifyVector:

  Simplify arrays of scalar values to atomic vectors.

- simplifyDataFrame:

  Simplify arrays of records to data frames. Has no effect unless
  `simplifyVector` is also `TRUE`.

- simplifyMatrix:

  Simplify regular arrays of arrays to matrices and higher-dimensional
  arrays. Has no effect unless `simplifyVector` is also `TRUE`.

- nestedDataFrame:

  In a data frame, whether a field that holds objects becomes a data
  frame column, as in jsonlite, or, if `FALSE`, a list column of named
  lists. Has no effect unless `simplifyDataFrame` is in effect. jsonlite
  has no such argument.

## Value

An R object: a named list for a JSON object; a list, atomic vector,
matrix, array or data frame for a JSON array; a length-one vector for a
JSON scalar; and `NULL` for JSON `null`.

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
writes for a matrix or an array.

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
scalars of different types stay lists of records.

A data frame column has one column for every key that occurs in the
field's objects. That suits objects with the same few keys in every
record. Where the keys are data, such as an object that maps identifiers
to values, there is a column for every identifier, mostly filled with
`NA`, and the result can be many times larger than the JSON text. Use
`nestedDataFrame = FALSE` for such input: a field that holds objects is
then a list column with one named list per record.

## See also

[`toJSON()`](https://ninohardt.github.io/glazelite/reference/toJSON.md)
for the reverse conversion,
[`read_json()`](https://ninohardt.github.io/glazelite/reference/read_json.md)
to parse a file.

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
```
