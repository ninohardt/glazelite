#include <R.h>
#include <Rinternals.h>
#include <R_ext/Rdynload.h>

extern SEXP glazelite_to_json(SEXP, SEXP);
extern SEXP glazelite_write_json(SEXP, SEXP, SEXP);
extern SEXP glazelite_stream_batch(SEXP, SEXP, SEXP, SEXP);
extern SEXP glazelite_from_json(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP glazelite_from_ndjson(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP glazelite_read_ndjson(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP glazelite_read_json(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP glazelite_from_toml(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP glazelite_read_toml(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP glazelite_to_toml(SEXP, SEXP, SEXP);
extern SEXP glazelite_from_yaml(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP glazelite_read_yaml(SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP glazelite_to_yaml(SEXP, SEXP);
extern SEXP glazelite_ndjson_open(SEXP, SEXP);
extern SEXP glazelite_ndjson_page(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP);
extern SEXP glazelite_ndjson_close(SEXP);
extern SEXP glazelite_validate(SEXP);
extern SEXP glazelite_minify(SEXP);
extern SEXP glazelite_prettify(SEXP, SEXP);
extern SEXP glazelite_has_backend(void);
extern SEXP glazelite_base64_encode(SEXP, SEXP);
extern SEXP glazelite_base64_decode(SEXP, SEXP);
extern SEXP glazelite_serialize_json(SEXP, SEXP, SEXP, SEXP);

static const R_CallMethodDef call_methods[] = {
  {"glazelite_to_json", (DL_FUNC) &glazelite_to_json, 2},
  {"glazelite_write_json", (DL_FUNC) &glazelite_write_json, 3},
  {"glazelite_stream_batch", (DL_FUNC) &glazelite_stream_batch, 4},
  {"glazelite_from_json", (DL_FUNC) &glazelite_from_json, 6},
  {"glazelite_from_ndjson", (DL_FUNC) &glazelite_from_ndjson, 6},
  {"glazelite_read_ndjson", (DL_FUNC) &glazelite_read_ndjson, 5},
  {"glazelite_read_json", (DL_FUNC) &glazelite_read_json, 6},
  {"glazelite_from_toml", (DL_FUNC) &glazelite_from_toml, 5},
  {"glazelite_read_toml", (DL_FUNC) &glazelite_read_toml, 5},
  {"glazelite_to_toml", (DL_FUNC) &glazelite_to_toml, 3},
  {"glazelite_from_yaml", (DL_FUNC) &glazelite_from_yaml, 5},
  {"glazelite_read_yaml", (DL_FUNC) &glazelite_read_yaml, 5},
  {"glazelite_to_yaml", (DL_FUNC) &glazelite_to_yaml, 2},
  {"glazelite_ndjson_open", (DL_FUNC) &glazelite_ndjson_open, 2},
  {"glazelite_ndjson_page", (DL_FUNC) &glazelite_ndjson_page, 6},
  {"glazelite_ndjson_close", (DL_FUNC) &glazelite_ndjson_close, 1},
  {"glazelite_validate", (DL_FUNC) &glazelite_validate, 1},
  {"glazelite_minify", (DL_FUNC) &glazelite_minify, 1},
  {"glazelite_prettify", (DL_FUNC) &glazelite_prettify, 2},
  {"glazelite_has_backend", (DL_FUNC) &glazelite_has_backend, 0},
  {"glazelite_base64_encode", (DL_FUNC) &glazelite_base64_encode, 2},
  {"glazelite_base64_decode", (DL_FUNC) &glazelite_base64_decode, 2},
  {"glazelite_serialize_json", (DL_FUNC) &glazelite_serialize_json, 4},
  {NULL, NULL, 0}
};

void R_init_glazelite(DllInfo* dll) {
  R_registerRoutines(dll, NULL, call_methods, NULL, NULL);
  R_useDynamicSymbols(dll, FALSE);
  R_forceSymbols(dll, TRUE);
}
