#' Check names outside a reference's coverage with GBIF
#'
#' Opt in before calling [align_taxa()] or [create_taxonomic_update_lookup()].
#' A live GBIF request sends the submitted name only when its genus lacks an
#' accepted record and its full name is absent from the reference. Results are
#' cached by full name in this object, since homonyms can differ by epithet.
#' An exact outside match or a higher-rank match to the same genus skips
#' alignment. Variants, unavailable classifications and connection failures
#' continue through normal matching. Save the output to reproduce a live check.
#'
#' @param resources A reference or prepared [prepare_taxonomic_resources()] object.
#' @param phyla Character vector of phyla covered by the reference, e.g.
#'   `"Tracheophyta"` for WCVP.
#' @param checklist_key GBIF checklist UUID. Defaults to the GBIF backbone.
#' @return Prepared resources. Alignments include `gbif_match`, `gbif_phylum`,
#'   `gbif_checklist` and `gbif_date` (UTC). A blocked row has alignment code
#'   `match_00_out_of_scope` and no taxon ID.
#' @export
with_gbif_scope <- function(resources, phyla,
                            checklist_key = "d7dddbf4-2cf0-4f39-9b2a-bb099caae36c") {
  if (!is.character(phyla) || !length(phyla) || anyNA(phyla) || any(!nzchar(trimws(phyla)))) {
    stop("Supply the phyla covered by this reference.")
  }
  resources <- ensure_prepared_resources(resources)
  ref <- flatten_resources(resources)
  current <- ref$taxonomic_status %in% "accepted"
  attr(resources, "gbif_scope") <- list(
    genera = unique(c(ref$genus[current], ref$canonical_name[current & ref$taxon_rank %in% "genus"])),
    names = unique(c(ref$canonical_name, ref$scientific_name)),
    phyla = phyla, key = checklist_key, cache = new.env(parent = emptyenv())
  )
  resources
}

gbif_query <- function(x, key) {
  if (!requireNamespace("rgbif", quietly = TRUE)) stop("Install rgbif for GBIF scope checks.")
  rgbif::name_backbone_checklist(x, checklistKey = key, bucket_size = 100)
}

screen_gbif <- function(rows, scope) {
  name <- trimws(rows$original_name)
  genus <- sub("[[:space:]].*", "", name)
  ask <- !genus %in% scope$genera & !name %in% scope$names & !is.na(name) & nzchar(name)
  todo <- setdiff(unique(name[ask]), ls(scope$cache, all.names = TRUE))
  if (length(todo)) {
    tryCatch({
      ans <- gbif_query(todo, scope$key)
      if ("is_alternative" %in% names(ans)) ans <- ans[!ans$is_alternative %in% TRUE, ]
      for (q in todo) {
        hit <- which(ans$verbatim_name == q)
        if (length(hit) != 1L) next
        field <- function(col) if (col %in% names(ans)) as.character(ans[[col]][hit]) else NA_character_
        scope$cache[[q]] <- c(match = field("matchType"), phylum = field("phylum"),
          rank = field("rank"), canonical = field("canonicalName"), date = format(Sys.time(), "%Y-%m-%d", tz = "UTC"))
      }
    }, error = function(e) warning("GBIF scope check failed, continuing alignment: ",
                                   conditionMessage(e), call. = FALSE))
  }
  value <- function(col) vapply(name, function(q) {
    if (is.na(q) || !nzchar(q) || is.null(scope$cache[[q]])) return(NA_character_)
    scope$cache[[q]][[col]]
  }, character(1), USE.NAMES = FALSE)
  rows$gbif_match <- value("match")
  rows$gbif_phylum <- value("phylum")
  rows$gbif_date <- value("date")
  rows$gbif_checklist <- ifelse(ask, scope$key, NA_character_)
  confident <- rows$gbif_match == "EXACT" |
    (rows$gbif_match == "HIGHERRANK" & toupper(value("rank")) == "GENUS" & value("canonical") == genus)
  i <- which(ask & confident & !is.na(rows$gbif_phylum) & nzchar(rows$gbif_phylum) &
               !rows$gbif_phylum %in% scope$phyla)
  rows$checked[i] <- TRUE
  rows$alignment_code[i] <- "match_00_out_of_scope"
  rows$aligned_reason[i] <- paste0(genus[i], " is in ", rows$gbif_phylum[i],
                                   " (GBIF), outside the reference scope")
  rows
}
