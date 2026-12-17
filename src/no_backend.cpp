#include "glazelite.h"

// Whether this build contains the reader and the writer; see glazelite.h.
extern "C" SEXP glazelite_has_backend(void) {
#ifdef GLAZELITE_NO_BACKEND
  return Rf_ScalarLogical(FALSE);
#else
  return Rf_ScalarLogical(TRUE);
#endif
}

#ifdef GLAZELITE_NO_BACKEND

// Stand-ins for the entry points of the readers and writers (glaze_reader.cpp,
// glaze_writer.cpp and the TOML and YAML files).
// They use nothing beyond the R API, so that they compile everywhere.
namespace {

SEXP unavailable() {
  Rf_error("%s",
           "glazelite cannot be used on this system: it was built with a C++ "
           "compiler or standard library that is too old for the 'Glaze' "
           "library. Install glazelite from source with a newer compiler "
           "toolchain, or use the 'jsonlite' package. See ?glazelite_available.");
  return R_NilValue;  // not reached
}

}  // namespace

extern "C" SEXP glazelite_to_json(SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_write_json(SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_stream_batch(SEXP, SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_from_json(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_from_ndjson(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_read_ndjson(SEXP, SEXP, SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_read_json(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_from_toml(SEXP, SEXP, SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_read_toml(SEXP, SEXP, SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_to_toml(SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_from_yaml(SEXP, SEXP, SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_read_yaml(SEXP, SEXP, SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_to_yaml(SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_ndjson_open(SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_ndjson_page(SEXP, SEXP, SEXP, SEXP, SEXP, SEXP) { return unavailable(); }
extern "C" SEXP glazelite_ndjson_close(SEXP) { return unavailable(); }
extern "C" SEXP glazelite_validate(SEXP) { return unavailable(); }
extern "C" SEXP glazelite_minify(SEXP) { return unavailable(); }
extern "C" SEXP glazelite_prettify(SEXP, SEXP) { return unavailable(); }

#endif  // GLAZELITE_NO_BACKEND
