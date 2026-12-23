test_that("GBIF scope checks only gaps, caches queries and preserves uncertain matches", {
  ref <- sample_taxonomic_resources()
  gaps <- c("Boronella moss", "Sphagnum fallax", "Cladonia sp.", "Boroniaa serrulata",
            "Unknown sp.", "Other sp.", "Odd sp.")
  calls <- 0L
  local_mocked_bindings(gbif_query = function(x, key) {
    calls <<- calls + 1L
    expect_setequal(x, gaps)
    data.frame(verbatim_name = gaps, phylum = c("Ascomycota", "Bryophyta", "Ascomycota",
      "Ascomycota", NA, "Tracheophyta", "Ascomycota"),
      matchType = c("EXACT", "EXACT", "HIGHERRANK", "VARIANT", "NONE", "EXACT", "HIGHERRANK"),
      rank = c("SPECIES", "SPECIES", "GENUS", "SPECIES", NA, "SPECIES", "FAMILY"),
      canonicalName = c(NA, NA, "Cladonia", NA, NA, NA, "Otheraceae"))[7:1, ]
  })
  scope <- with_gbif_scope(ref, "Tracheophyta")
  x <- c(gaps, "Boronia typo", "Boronella", "Sphagnum fallax")
  out <- create_taxonomic_update_lookup(x, scope, quiet = TRUE)
  expect_equal(out$original_name, x)
  blocked <- c(1:3, 10)
  expect_equal(which(out$alignment_code %in% "match_00_out_of_scope"), blocked)
  expect_true(all(is.na(out$accepted_name[blocked])))
  expect_equal(out$gbif_match[4], "VARIANT")
  expect_true(all(is.na(out$gbif_date[8:9])))
  expect_equal(out$accepted_name[4], "Boronia serrulata")
  expect_equal(align_taxa(x[1], scope)$alignment_code, "match_00_out_of_scope")
  expect_equal(calls, 1L)
})

test_that("GBIF is opt-in and failures preserve normal alignment", {
  local_mocked_bindings(gbif_query = function(...) stop("offline"))
  ref <- sample_taxonomic_resources()
  x <- "Boroniaa serrulata"
  normal <- align_taxa(x, ref)
  expect_warning(result <- align_taxa(x, with_gbif_scope(ref, "Tracheophyta")), "offline")
  expect_identical(result[names(normal)], normal)
  expect_error(with_gbif_scope(ref, character()), "phyla")
})
