test_that("conservative matching protects genus, hybrid identity and synonyms", {
  nm <- c("Salix", "Salix × fragilis", "Salix euxina", "Salix fragilis",
          "Mesua", "Musa", "Musa borneensis", "Polystichum alpinum",
          "Platanus × acerifolia", "Platanus × hispanica", "Mesua ferrea")
  ref <- dplyr::tibble(
    canonical_name = nm, scientific_name = paste(nm, "L."),
    taxon_rank = ifelse(grepl(" ", nm), "species", "genus"),
    taxonomic_status = replace(replace(rep("accepted", length(nm)), 4, "misapplied"), 9, "synonym"),
    taxonomic_dataset = "sample", genus = sub(" .*", "", nm),
    taxon_ID = as.character(seq_along(nm)),
    accepted_name_usage_ID = replace(taxon_ID, c(4, 9), c("3", "10"))
  )
  ref$taxonomic_dataset <- "WCVP"
  ref$taxonomic_status[10] <- "artificial hybrid"
  ref <- dplyr::bind_rows(ref, dplyr::mutate(ref[9, ], taxon_ID = "12", taxonomic_status = "invalid"))
  prep <- prepare_taxonomic_resources(ref, conservative = TRUE)
  query <- c("Salix fragilis", "Mesua borneensis", "Polytrichum alpinum",
             "Platanus acerifolia", "Mesua ferreae", "Salix × fragilis")
  out <- create_taxonomic_update_lookup(query, prep, quiet = TRUE)
  expect_equal(out$accepted_name[match(query, out$original_name)],
               c(nm[2], "Mesua", NA, nm[10], nm[11], nm[2]))
  expect_true("misapplied" %in% prepare_taxonomic_resources(ref)$species$synonym$taxonomic_status)
})

test_that("genus filtering happens before fuzzy ranking", {
  choices <- c("Musa borneensis", "Mesua borneensiss")
  expect_equal(match_same_genus("Mesua borneensis", choices, 3, 0.2), choices[2])
  expect_true(is.na(match_same_genus("Mesua", "Musa", 2, 0.35)))
})

test_that("conservative matching handles empty batches and exact-only queries", {
  expect_identical(match_same_genus(character(), "Aster", 1, 0.2), character())
  ref <- sample_taxonomic_resources()
  ref$canonical_name[1] <- "Boronia × serrulata"
  prep <- prepare_taxonomic_resources(ref, conservative = TRUE)
  hybrid <- align_taxa("Boronia serrulata", prep, fuzzy_matches = FALSE)
  expect_equal(hybrid$alignment_code, "match_01e_unsigned_hybrid")
  miss <- align_taxa("Boronja serulata", prep, fuzzy_matches = FALSE)
  expect_true(is.na(miss$aligned_name))
  typo <- align_taxa("Boronja serulata", prep, imprecise_fuzzy_matches = TRUE)
  expect_true(is.na(typo$aligned_name))
})
