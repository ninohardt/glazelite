# Flatten nested data frames

A data frame read from JSON records has a data frame column for each
field that holds objects. `flatten()` replaces each such column by its
columns, named with the name of the field, a dot and the name of the
inner column, such as `point.x`. The other columns come first, in their
order, followed by the columns of the data frame columns. This is what
jsonlite's `flatten()` returns, and what `fromJSON(flatten = TRUE)` does
to every data frame it reads.

## Usage

``` r
flatten(x, recursive = TRUE)
```

## Arguments

- x:

  A data frame.

- recursive:

  Whether data frame columns inside data frame columns are flattened as
  well. If `FALSE`, only the top level is flattened.

## Value

A data frame of class `"data.frame"` with automatic row names, or `x`
itself when it has no data frame column.

## Details

List columns are kept as they are.

## See also

[`fromJSON()`](https://ninohardt.github.io/glazelite/reference/fromJSON.md),
whose `flatten` argument does this while reading.

## Examples

``` r
x <- fromJSON('[{"id": 1, "at": {"x": 0.5, "y": {"z": 2}}},
                {"id": 2, "at": {"x": 1.5}}]')
str(x)
#> 'data.frame':    2 obs. of  2 variables:
#>  $ id: int  1 2
#>  $ at:'data.frame':  2 obs. of  2 variables:
#>   ..$ x: num  0.5 1.5
#>   ..$ y:'data.frame':    2 obs. of  1 variable:
#>   .. ..$ z: int  2 NA
str(flatten(x))
#> 'data.frame':    2 obs. of  3 variables:
#>  $ id    : int  1 2
#>  $ at.x  : num  0.5 1.5
#>  $ at.y.z: int  2 NA
str(flatten(x, recursive = FALSE))
#> 'data.frame':    2 obs. of  3 variables:
#>  $ id  : int  1 2
#>  $ at.x: num  0.5 1.5
#>  $ at.y:'data.frame':    2 obs. of  1 variable:
#>   ..$ z: int  2 NA
```
