# utils_housing.R
# Helpers for the housing measures of the Single Mom Index.
#   clean_hud_fmr()         reads HUD's county-level Fair Market Rent file and returns one row per county
#   hud_area_codes()        lists the HUD Fair Market Rent area(s) each county belongs to
#   clean_hud_safmr()       reads HUD's Small Area Fair Market Rent file (one row per ZIP code and metro area)
#   county_safmr()          turns ZIP-code rents into one rent per county, weighted by single-mother renter households,
#                           using only the Small Area rents set for the county's own HUD area
#   add_housing_measures()  adds rent burden, housing wage and childcare-plus-rent measures,
#                           with both the county Fair Market Rent and the Small Area version
# Used by 02_clean.R and 03_build_index.R.

library(dplyr)
library(stringr)
library(readxl)

# ---- HUD Fair Market Rents ------------------------------------------------------
# HUD's county-level file has one row per county, except in New England, where Fair Market
# Rents are set for towns. The 10-digit FIPS code is state (2) + county (3) + county
# subdivision (5); outside New England the last five digits are 99999. Towns are combined
# into a county value weighted by population, so every county has one row.
# ct_xwalk (from build_ct_crosswalk() in utils_connecticut.R) assigns Connecticut towns to the
# 2022 planning regions the ACS uses, weighted by each town's 2022 population.
clean_hud_fmr <- function(path, ct_xwalk = NULL) {
  raw <- read_excel(path, sheet = 1)
  names(raw) <- tolower(str_trim(names(raw)))

  pick <- function(pattern, required = TRUE) {
    hit <- grep(pattern, names(raw), value = TRUE)
    if (length(hit) == 0) {
      if (required) stop("HUD file: no column matching '", pattern, "'. Columns are: ",
                         paste(names(raw), collapse = ", "))
      return(NA_character_)
    }
    hit[1]
  }
  fips_col <- pick("^fips")
  pop_col  <- pick("^pop", required = FALSE)
  area_col <- pick("areaname|area_name", required = FALSE)
  fmr_cols <- vapply(0:4, \(b) pick(paste0("^fmr_?", b, "$")), character(1))

  # FIPS can arrive as a number (leading zero dropped) or as text
  fips_txt <- function(x) {
    if (is.numeric(x)) sprintf("%010.0f", x) else str_pad(str_trim(as.character(x)), 10, pad = "0")
  }

  rows <- tibble(
    fips10 = fips_txt(raw[[fips_col]]),
    pop    = if (is.na(pop_col)) NA_real_ else suppressWarnings(as.numeric(raw[[pop_col]])),
    area   = if (is.na(area_col)) NA_character_ else as.character(raw[[area_col]]),
    fmr_0  = suppressWarnings(as.numeric(raw[[fmr_cols[1]]])),
    fmr_1  = suppressWarnings(as.numeric(raw[[fmr_cols[2]]])),
    fmr_2  = suppressWarnings(as.numeric(raw[[fmr_cols[3]]])),
    fmr_3  = suppressWarnings(as.numeric(raw[[fmr_cols[4]]])),
    fmr_4  = suppressWarnings(as.numeric(raw[[fmr_cols[5]]]))
  ) |>
    mutate(GEOID = str_sub(fips10, 1, 5),
           pop   = coalesce(pop, 0))

  if (!is.null(ct_xwalk)) {
    ct_map <- ct_xwalk |> transmute(fips_key = paste0("09", cousub), region, pop_2022 = pop)
    rows <- rows |>
      mutate(fips_key = paste0(str_sub(fips10, 1, 2), str_sub(fips10, 6, 10))) |>
      left_join(ct_map, by = "fips_key") |>
      mutate(GEOID = coalesce(region, GEOID),
             pop   = if_else(is.na(region), pop, pop_2022)) |>
      select(-fips_key, -region, -pop_2022)
  }

  # Population-weighted mean; plain mean if no populations are given
  wmean <- function(x, w) if (sum(w[!is.na(x)]) > 0) weighted.mean(x, w, na.rm = TRUE) else mean(x, na.rm = TRUE)

  rows |>
    group_by(GEOID) |>
    summarise(
      fmr_rows  = n(),                                   # more than 1 = New England towns combined
      fmr_areas = n_distinct(area),
      fmr_area  = paste(sort(unique(na.omit(area))), collapse = "; "),
      across(fmr_0:fmr_4, \(x) wmean(x, pop)),
      .groups = "drop"
    ) |>
    split_valdez_cordova() |>
    mutate(state_code = str_sub(GEOID, 1, 2), .after = GEOID)
}

# Alaska's Valdez-Cordova Census Area (02261) was split in 2019 into Chugach (02063) and
# Copper River (02066). If a file still uses the old area, give both new areas its values.
split_valdez_cordova <- function(df) {
  if (!"02261" %in% df$GEOID || any(c("02063", "02066") %in% df$GEOID)) return(df)
  old <- df[df$GEOID == "02261", ]
  bind_rows(df[df$GEOID != "02261", ], mutate(old, GEOID = "02063"), mutate(old, GEOID = "02066"))
}

# ---- HUD Small Area Fair Market Rents --------------------------------------------
# Area codes are compared without spaces or punctuation, in upper case.
norm_area_code <- function(x) toupper(gsub("[^A-Za-z0-9]", "", as.character(x)))

# Which HUD Fair Market Rent area(s) each county belongs to, from the county-level FMR file.
# Counties are the first five digits of HUD's 10-digit code, before any Connecticut remapping,
# so Connecticut keeps its old counties here, as in the Census 2020 ZCTA-county file.
# New England counties can belong to several areas (HUD sets their rents by town).
hud_area_codes <- function(path) {
  raw <- read_excel(path, sheet = 1)
  names(raw) <- tolower(str_trim(names(raw)))
  fips_col <- grep("^fips", names(raw), value = TRUE)[1]
  code_col <- grep("metro_code|area_?code|areacode", names(raw), value = TRUE)[1]   # FY2022 calls it metro_code
  if (is.na(code_col)) stop("HUD FMR file: no HUD area code column. Columns are: ",
                            paste(names(raw), collapse = ", "))
  fips <- raw[[fips_col]]
  fips <- if (is.numeric(fips)) sprintf("%010.0f", fips) else str_pad(str_trim(as.character(fips)), 10, pad = "0")
  tibble(GEOID = str_sub(fips, 1, 5), hud_area_code = norm_area_code(raw[[code_col]])) |>
    distinct()
}

# HUD sets Small Area Fair Market Rents by ZIP code inside metro areas. A ZIP code can be
# listed under more than one area, so the area code is kept with each row.
clean_hud_safmr <- function(path) {
  raw <- read_excel(path, sheet = 1)
  names(raw) <- tolower(str_squish(names(raw)))

  zip_col  <- grep("zip", names(raw), value = TRUE)[1]
  code_col <- grep("area code|area_code|areacode", names(raw), value = TRUE)[1]
  if (is.na(zip_col) || is.na(code_col)) stop("Small Area FMR file: no ZIP code or HUD area code column. Columns are: ",
                                              paste(names(raw), collapse = ", "))
  # Rent columns: "safmr 2br" and the like, but not the 90% / 110% payment standard columns
  rent_col <- function(b) {
    hit <- grep(paste0("safmr.*", b, " ?br|", b, " ?br.*safmr"), names(raw), value = TRUE)
    hit <- hit[!grepl("%|payment|standard", hit)]
    if (length(hit) == 0) stop("Small Area FMR file: no ", b, "-bedroom rent column. Columns are: ",
                               paste(names(raw), collapse = ", "))
    hit[1]
  }
  cols <- vapply(0:4, rent_col, character(1))

  tibble(
    zip     = str_pad(str_trim(as.character(raw[[zip_col]])), 5, pad = "0"),
    hud_area_code = norm_area_code(raw[[code_col]]),
    safmr_0 = suppressWarnings(as.numeric(raw[[cols[1]]])),
    safmr_1 = suppressWarnings(as.numeric(raw[[cols[2]]])),
    safmr_2 = suppressWarnings(as.numeric(raw[[cols[3]]])),
    safmr_3 = suppressWarnings(as.numeric(raw[[cols[4]]])),
    safmr_4 = suppressWarnings(as.numeric(raw[[cols[5]]]))
  ) |>
    filter(!is.na(safmr_2)) |>
    distinct(zip, hud_area_code, .keep_all = TRUE)
}

# One Small Area rent per county.
#   rel_path      Census 2020 ZCTA-to-county relationship file (pipe-delimited)
#   zcta_renters  ACS by ZCTA: single-mother renter households (B25115_025) and all renter
#                 households (B25003_003)
#   area_codes    from hud_area_codes(): a county only takes the Small Area rents HUD set for
#                 its own Fair Market Rent area, so non-metro counties (which have none) and
#                 ZIP codes listed under a neighbouring metro area do not borrow its rents
# ZIP codes are matched to ZCTAs by their 5-digit code. Each ZCTA's households are split among
# the counties it crosses by land area, then each county's rent is the average of its ZIP
# rents weighted by single-mother renter households (renter, female householder, own children
# under 18), since their budgets differ from renters overall. A county whose ZCTAs show no
# single-mother renters (small counts, often zero in the ACS) is weighted by all renters
# instead; safmr_weight records which. safmr_coverage is the share of that weight living in
# ZCTAs that have a Small Area rent: close to 1 in metro counties, 0 in rural ones.
# The 2020 file uses Connecticut's old counties; ct_xwalk moves them to the 2022 planning regions.
county_safmr <- function(safmr, rel_path, zcta_renters, area_codes, ct_xwalk = NULL) {
  rel <- read.delim(rel_path, sep = "|", colClasses = "character")
  pick <- function(pattern) {
    hit <- grep(pattern, names(rel), value = TRUE)
    if (length(hit) == 0) stop("Relationship file: no column matching '", pattern, "'.")
    hit[1]
  }
  parts <- tibble(
    zcta        = rel[[pick("^GEOID_ZCTA5")]],
    GEOID       = rel[[pick("^GEOID_COUNTY")]],
    aland_zcta  = as.numeric(rel[[pick("^AREALAND_ZCTA5")]]),
    aland_part  = as.numeric(rel[[pick("^AREALAND_PART")]])
  ) |>
    filter(zcta != "", GEOID != "") |>
    group_by(zcta) |>
    mutate(land_share = if_else(aland_zcta > 0, aland_part / aland_zcta, 1 / n())) |>
    ungroup()

  renters <- zcta_renters |>
    transmute(zcta     = GEOID,
              renters  = coalesce(renter_householdsE, 0),
              sm_renters = coalesce(renter_single_mom_kidsE, 0))

  # Plain mean when a county's pieces have no renters to weight by
  wmean <- function(x, w) {
    ok <- !is.na(x)
    if (!any(ok)) return(NA_real_)
    if (sum(w[ok]) > 0) weighted.mean(x[ok], w[ok]) else mean(x[ok])
  }

  # The Small Area rent for each ZCTA-county piece: the ZIP code's rent in the county's own
  # HUD area (averaged in the rare case a New England county spans two areas listing the ZIP)
  piece_rent <- parts |>
    distinct(zcta, GEOID) |>
    inner_join(area_codes, by = "GEOID", relationship = "many-to-many") |>
    inner_join(safmr, by = c("zcta" = "zip", "hud_area_code"), relationship = "many-to-one") |>
    group_by(zcta, GEOID) |>
    summarise(across(safmr_0:safmr_4, mean), .groups = "drop")

  out <- parts |>
    left_join(renters, by = "zcta", relationship = "many-to-one") |>
    mutate(renters_part    = coalesce(renters, 0) * land_share,
           sm_renters_part = coalesce(sm_renters, 0) * land_share) |>
    left_join(piece_rent, by = c("zcta", "GEOID"), relationship = "one-to-one") |>
    group_by(GEOID) |>
    mutate(
      safmr_weight = if_else(sum(sm_renters_part) > 0, "single-mother renters", "all renters"),
      w = if_else(safmr_weight == "single-mother renters", sm_renters_part, renters_part)
    ) |>
    summarise(
      safmr_weight   = first(safmr_weight),
      safmr_zctas    = sum(!is.na(safmr_2)),
      safmr_coverage = if (sum(w) > 0) sum(w[!is.na(safmr_2)]) / sum(w) else mean(!is.na(safmr_2)),
      across(safmr_0:safmr_4, \(x) wmean(x, w)),
      .groups = "drop"
    ) |>
    split_valdez_cordova()

  if (!is.null(ct_xwalk)) out <- remap_ct_to_regions(out, ct_xwalk)
  out
}

# ---- Housing measures -------------------------------------------------------------
# Expects these columns (made in 03_build_index.R):
#   income, income_moe               median income of single-mother families with children under 18
#   annual_center_infant             annual price of infant center care
#   effective_minwage                county minimum wage (state rate adjusted for local rates)
#   fmr_2                            HUD Fair Market Rent, 2 bedrooms (monthly)
#   median_rent_2brE / _2brM         ACS median gross rent, 2 bedrooms (monthly) and its MOE
#   owner_single_mom_kidsE/M, renter_single_mom_kidsE/M   ACS B25115
# moe_ratio() and moe_prop() come from tidycensus.
# If the Small Area columns (safmr_2, safmr_coverage) are present, the same rent measures are
# also calculated with rent_2br_safmr: the county's Small Area rent where at least
# min_coverage of its renters live in ZIP codes that have one, and its county Fair Market Rent
# otherwise (rural counties, which have no Small Area rents).
add_housing_measures <- function(df, weeks_per_year = 52, fulltime_hours = 40, affordable_share = 0.30,
                                 min_coverage = 0.9) {
  out <- df |>
    mutate(
      # Rent at HUD's Fair Market Rent for a 2-bedroom unit
      annual_rent_fmr2    = fmr_2 * 12,
      rent_share_fmr2     = annual_rent_fmr2 / income,
      rent_share_fmr2_moe = moe_ratio(annual_rent_fmr2, income, 0, income_moe),

      # Housing wage: hourly pay needed for 2-bedroom rent to take no more than 30% of
      # full-time, full-year earnings (the National Low Income Housing Coalition's definition)
      housing_wage_2br = annual_rent_fmr2 / affordable_share / (fulltime_hours * weeks_per_year),
      housing_wage_to_minwage = housing_wage_2br / effective_minwage,

      # Weekly hours of minimum-wage work needed to pay the rent
      hours_minwage_rent = (annual_rent_fmr2 / weeks_per_year) / effective_minwage,

      # Cross-check: ACS median gross rent for 2-bedroom units (what renters actually pay)
      annual_rent_acs2     = median_rent_2brE * 12,
      rent_share_acs2      = annual_rent_acs2 / income,
      rent_share_acs2_moe  = moe_ratio(annual_rent_acs2, income, median_rent_2brM * 12, income_moe),

      # Childcare and rent together, and what is left of income after both
      childcare_rent_share     = (annual_center_infant + annual_rent_fmr2) / income,
      childcare_rent_share_moe = moe_ratio(annual_center_infant + annual_rent_fmr2, income, 0, income_moe),
      income_left_after_childcare_rent = income - annual_center_infant - annual_rent_fmr2,

      # How many single-mother households rent
      single_mom_households_kidsE = owner_single_mom_kidsE + renter_single_mom_kidsE,
      single_mom_households_kidsM = sqrt(owner_single_mom_kidsM^2 + renter_single_mom_kidsM^2),
      renter_share_single_mom     = renter_single_mom_kidsE / single_mom_households_kidsE,
      renter_share_single_mom_moe = moe_prop(renter_single_mom_kidsE, single_mom_households_kidsE,
                                             renter_single_mom_kidsM, single_mom_households_kidsM),

      # HUD's cost-burden thresholds
      rent_burden_fmr2 = case_when(
        is.na(rent_share_fmr2)  ~ NA_character_,
        rent_share_fmr2 > 0.50  ~ "severe (over 50%)",
        rent_share_fmr2 > 0.30  ~ "burdened (30-50%)",
        TRUE                    ~ "not burdened (30% or less)"
      )
    )

  if (!all(c("safmr_2", "safmr_coverage") %in% names(out))) return(out)

  out |>
    mutate(
      rent_source_safmr = if_else(!is.na(safmr_2) & coalesce(safmr_coverage, 0) >= min_coverage,
                                  "Small Area FMR", "county FMR"),
      rent_2br_safmr    = if_else(rent_source_safmr == "Small Area FMR", safmr_2, fmr_2),
      rent_change_safmr = rent_2br_safmr / fmr_2 - 1,      # Small Area rent vs county FMR

      annual_rent_safmr2     = rent_2br_safmr * 12,
      rent_share_safmr2      = annual_rent_safmr2 / income,
      rent_share_safmr2_moe  = moe_ratio(annual_rent_safmr2, income, 0, income_moe),
      housing_wage_safmr2    = annual_rent_safmr2 / affordable_share / (fulltime_hours * weeks_per_year),
      hours_minwage_rent_safmr2 = (annual_rent_safmr2 / weeks_per_year) / effective_minwage,
      childcare_rent_share_safmr2 = (annual_center_infant + annual_rent_safmr2) / income,
      income_left_after_childcare_rent_safmr2 = income - annual_center_infant - annual_rent_safmr2,
      rent_burden_safmr2 = case_when(
        is.na(rent_share_safmr2)  ~ NA_character_,
        rent_share_safmr2 > 0.50  ~ "severe (over 50%)",
        rent_share_safmr2 > 0.30  ~ "burdened (30-50%)",
        TRUE                      ~ "not burdened (30% or less)"
      )
    )
}
