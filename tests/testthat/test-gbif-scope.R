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

test_that("the GBIF wrapper passes the selected checklist and bounded batch size", {
  skip_if_not_installed("rgbif")
  local_mocked_bindings(name_backbone_checklist = function(name_data, checklistKey, bucket_size) {
    expect_identical(name_data, "Sphagnum fallax")
    expect_identical(checklistKey, "fixture")
    expect_equal(bucket_size, 100)
    data.frame(verbatim_name = name_data, matchType = "EXACT", phylum = "Bryophyta")
  }, .package = "rgbif")
  scope <- with_gbif_scope(sample_taxonomic_resources(), "Tracheophyta", "fixture")
  result <- align_taxa("Sphagnum fallax", scope)
  expect_equal(result$gbif_checklist, "fixture")
  expect_match(result$gbif_date, "^[0-9]{4}-[0-9]{2}-[0-9]{2}$")
  expect_match(result$aligned_reason, "Bryophyta")
  expect_true(is.na(result$taxon_ID))
})

test_that("synonym-only genera are checked by full name and alternatives cannot block", {
  calls <- list()
  local_mocked_bindings(gbif_query = function(x, key) {
    calls[[length(calls) + 1L]] <<- x
    data.frame(verbatim_name = c("Boronella green", "Boronella green", "Boronella moss"),
               is_alternative = c(TRUE, FALSE, FALSE), matchType = "EXACT",
               phylum = c("Ascomycota", "Tracheophyta", "Bryophyta"))
  })
  ref <- sample_taxonomic_resources()
  scope <- with_gbif_scope(ref, c("Tracheophyta", "Marchantiophyta"))
  x <- c("Boronella green", "Boronella moss", "Boronella moss", "Boronia typo")
  out <- align_taxa(x, scope)
  expect_equal(out$gbif_phylum, c("Tracheophyta", "Bryophyta", "Bryophyta", NA))
  expect_identical(which(out$alignment_code %in% "match_00_out_of_scope"), 2:3)
  expect_identical(align_taxa(rev(x), scope)$gbif_phylum, rev(out$gbif_phylum))
  expect_identical(calls, list(x[1:2]))
})

test_that("a partial response retries only missing or ambiguous names", {
  calls <- list()
  local_mocked_bindings(gbif_query = function(x, key) {
    calls[[length(calls) + 1L]] <<- x
    if (length(calls) == 1L) {
      return(data.frame(verbatim_name = x[c(1, 2, 2)], matchType = "EXACT",
                        phylum = c("Bryophyta", "Ascomycota", "Tracheophyta")))
    }
    data.frame(verbatim_name = x, matchType = "HIGHERRANK", phylum = "Bryophyta",
               rank = "GENUS", canonicalName = c("Other", "Sphagnum"))
  })
  scope <- with_gbif_scope(sample_taxonomic_resources(), "Tracheophyta")
  x <- c("Polytrichum alpinum", "Bryoria sp.", "Sphagnum sp.")
  first <- align_taxa(x, scope)
  expect_identical(which(first$alignment_code %in% "match_00_out_of_scope"), 1L)
  second <- align_taxa(x, scope)
  expect_identical(calls, list(x, x[2:3]))
  expect_identical(which(second$alignment_code %in% "match_00_out_of_scope"), c(1L, 3L))
})
