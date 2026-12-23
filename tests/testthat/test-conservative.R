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

test_that("an exact binomial beats its unsigned hybrid and the sign selects the hybrid", {
  ref <- sample_taxonomic_resources()
  hybrid <- dplyr::mutate(ref[1, ], canonical_name = "Boronia × serrulata",
    scientific_name = "Boronia × serrulata L.", taxon_ID = "h", accepted_name_usage_ID = "h")
  resources <- prepare_taxonomic_resources(dplyr::bind_rows(hybrid, ref), conservative = TRUE)
  query <- c("Boronia serrulata", "Boronia x serrulata", "Boronia × serrulata",
             "Boronia serrulata Sm.", "Boronia serrulata")
  out <- create_taxonomic_update_lookup(query, resources, quiet = TRUE)
  expect_identical(out$original_name, query)
  expect_identical(out$taxon_ID, c("sp1", "h", "h", "sp1", "sp1"))
  expect_identical(out$accepted_name[2:3], rep("Boronia × serrulata", 2))
})

test_that("an omitted sign cannot choose between conflicting synonym destinations", {
  ref <- sample_taxonomic_resources()
  homonyms <- dplyr::mutate(ref[c(3, 3), ], taxon_ID = c("h1", "h2"),
    accepted_name_usage_ID = c("sp1", "sp2"), genus = "Boronia",
    canonical_name = "Boronia × alba", scientific_name = c("Boronia × alba A.", "Boronia × alba B."))
  for (order in list(1:2, 2:1)) {
    prep <- prepare_taxonomic_resources(dplyr::bind_rows(ref, homonyms[order, ]), conservative = TRUE)
    out <- align_taxa("Boronia alba", prep)
    expect_equal(out$taxon_rank, "genus")
    expect_false(out$taxon_ID %in% homonyms$taxon_ID)
  }
})

test_that("excluding a misapplication alone never asserts the linked species", {
  ref <- sample_taxonomic_resources()
  ref$taxonomic_status[3] <- "misapplied"
  prep <- prepare_taxonomic_resources(ref, conservative = TRUE)
  out <- create_taxonomic_update_lookup("Boronia oldname", prep, quiet = TRUE)
  expect_equal(out$taxon_rank, "genus")
  expect_equal(out$accepted_name, "Boronia")
})

test_that("WCVP issue 48 examples work together in a mixed batch", {
  # Minimal offline fixture with the WCVP v16 relationships and competing
  # spellings from #48. IDs are local to this test.
  accepted <- c("Platanus × hispanica", "Larix × marschlinsii", "Prunus × yedoensis",
    "Tilia × europaea", "Populus × tomentosa", "Magnolia × alba", "Salix × fragilis",
    "Mesua ferrea", "Musa borneensis", "Solanum fallax", "Polystichum alpinum",
    "Caladenia gracilis", "Borreria capillaris", "Andropogon gerardi",
    "Loropetalum chinense", "Quercus fabri", "Trinia vulgaris", "Salix euxina")
  synonyms <- c("Platanus × acerifolia", "Larix × eurolepis", "Tilia × vulgaris",
                "Michelia × alba", "Salix fragilis")
  names <- c(accepted, synonyms)
  ref <- dplyr::tibble(
    taxon_ID = as.character(seq_along(names)),
    canonical_name = names, scientific_name = paste(names, "L."), taxon_rank = "species",
    taxonomic_status = c(rep("accepted", length(accepted)), rep("synonym", 4), "misapplied"),
    accepted_name_usage_ID = as.character(c(seq_along(accepted), 1, 2, 4, 6, 18)),
    genus = sub(" .*", "", names), taxonomic_dataset = "WCVP"
  )
  ref$taxonomic_status[c(1, 2, 6)] <- "artificial hybrid"
  prep <- prepare_taxonomic_resources(ref, conservative = TRUE)
  query <- c("Platanus acerifolia", "Larix eurolepis", "Prunus yedoensis",
    "Tilia vulgaris", "Populus tomentosa", "Michelia alba", "Salix fragilis",
    "Mesua borneensis", "Sphagnum fallax", "Polytrichum alpinum", "Cladonia gracilis",
    "Bryoria capillaris", "Andropogon gerardii", "Loropetalum chinensis", "Quercus fabrei")
  out <- create_taxonomic_update_lookup(query, prep, quiet = TRUE)
  expect_identical(out$accepted_name, c(accepted[1:7], "Mesua", rep(NA_character_, 4), accepted[14:16]))
  expect_identical(out$taxon_rank, c(rep("species", 7), "genus", rep(NA_character_, 4), rep("species", 3)))
  expect_true(all(is.na(out$aligned_name[9:12])))
})
