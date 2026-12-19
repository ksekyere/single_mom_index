# 02_clean.R
# Clean the raw downloads from 01_download.R into tidy, joinable tables.
# Every table leaves this script with the same keys:
#   GEOID       5-digit county FIPS code, as text with leading zeros ("01001")
#   state_code  2-digit state FIPS code ("01")
#   state       2-letter state abbreviation ("AL")
# No index measures are calculated here; that happens in 03_build_index.R.

library(dplyr)
library(stringr)
library(readxl)
library(here)
library(tidycensus)   # for the fips_codes lookup table
library(sf)

source(here("R", "utils_ndcp_names.R"))
source(here("R", "utils_housing.R"))
source(here("R", "utils_connecticut.R"))
source(here("R", "utils_minwage.R"))

raw_dir  <- here("data", "raw")
proc_dir <- here("data", "processed")
dir.create(proc_dir, recursive = TRUE, showWarnings = FALSE)

target_year <- 2022   # matches the 2018–2022 ACS and the last NDCP year

# State FIPS code <-> abbreviation, from tidycensus
state_lookup <- fips_codes |>
  distinct(state_code, state, state_name)

# ---- Childcare prices --------------------------------------------------------
ndcp_path <- file.path(raw_dir, "ndcp_2008_2022.xlsx")
excel_sheets(ndcp_path)   # check this once; change `sheet` below if the data is not on tab 1

childcare_raw <- read_excel(ndcp_path, sheet = 1, na = c("", "NA", "N/A", "."))

childcare_all <- clean_ndcp_names(childcare_raw)
write.csv(attr(childcare_all, "name_map"), file.path(proc_dir, "ndcp_name_map.csv"), row.names = FALSE)

# Latest price in the 2019-2022 collection cycle. Most counties have 2022 prices. Where a
# county has none for 2022 (in 2022 data: Arkansas and Vermont last reported in 2021, Missouri
# and Pennsylvania in 2020), its latest year from 2019-2021 is used, brought up to 2022 dollars
# with the BLS childcare price index (01_download.R). `childcare_price_year` records the year
# used. Indiana and New Mexico have no NDCP prices in any year and stay missing.
earliest_year <- target_year - 3
price_cols <- \(df) names(df)[startsWith(names(df), "price_") & !endsWith(names(df), "_flag")]

cpi_raw <- readRDS(file.path(raw_dir, "fred_cpi_childcare.rds"))
# Annual average of the months with a value (BLS leaves some months blank, as in 2020 when
# collection was suspended); each year needs at least 9 of 12 months
cpi_annual <- cpi_raw |>
  filter(!is.na(value)) |>
  mutate(year = as.integer(format(date, "%Y"))) |>
  group_by(year) |>
  summarise(cpi = mean(value), months = n(), .groups = "drop")
print(as.data.frame(filter(cpi_annual, year >= earliest_year, year <= target_year)))
cpi_ok <- cpi_annual$year[cpi_annual$months >= 9]
if (!all(earliest_year:target_year %in% cpi_ok))
  stop("The childcare price index has fewer than 9 months with values in: ",
       paste(setdiff(earliest_year:target_year, cpi_ok), collapse = ", "))
cpi_factor <- with(cpi_annual, setNames(cpi[year == target_year] / cpi, year))

childcare_years <- childcare_all |>
  mutate(
    GEOID      = str_pad(as.character(county_fips), 5, pad = "0"),
    state_code = str_sub(GEOID, 1, 2),
    study_year = as.integer(study_year),
    across(starts_with("price_") & !ends_with("_flag"), \(x) suppressWarnings(as.numeric(x)))
  ) |>
  filter(study_year >= earliest_year, study_year <= target_year)

pcols <- price_cols(childcare_years)
childcare <- childcare_years |>
  filter(rowSums(!is.na(across(all_of(pcols)))) > 0) |>   # rows with at least one price
  group_by(GEOID) |>
  slice_max(study_year, n = 1, with_ties = FALSE) |>
  ungroup() |>
  mutate(
    childcare_price_year = study_year,
    across(all_of(pcols), \(x) x * cpi_factor[as.character(study_year)])
  ) |>
  select(GEOID, state_code, state_abbr, county_name, study_year, childcare_price_year, starts_with("price_"))

older <- childcare |> filter(childcare_price_year < target_year) |> count(state_abbr, childcare_price_year)
if (nrow(older) > 0) {
  message("Counties using prices from before ", target_year, ", adjusted to ", target_year, " dollars:")
  print(older, n = Inf)
}

# Connecticut: town crosswalk from old counties to 2022 planning regions (see utils_connecticut.R)
ct_towns <- readRDS(file.path(raw_dir, "acs5_ct_towns_2021_2022.rds"))
ct_xwalk <- build_ct_crosswalk(ct_towns[["2021"]], ct_towns[["2022"]])
saveRDS(ct_xwalk, file.path(proc_dir, "ct_town_crosswalk.rds"))

childcare <- remap_ct_to_regions(childcare, ct_xwalk)

# Each county should appear once for the study year
dup_counties <- childcare |> count(GEOID) |> filter(n > 1)
if (nrow(dup_counties) > 0) warning(nrow(dup_counties), " counties appear more than once in the childcare data")

saveRDS(childcare, file.path(proc_dir, "childcare_2022.rds"))

# ---- ACS ---------------------------------------------------------------------
acs_raw <- readRDS(file.path(raw_dir, "acs5_2022_single_mom_county.rds"))

acs <- acs_raw |>
  mutate(state_code = str_sub(GEOID, 1, 2)) |>
  left_join(state_lookup, by = "state_code") |>
  rename(county_label = NAME) |>
  relocate(GEOID, state_code, state, state_name, county_label)

saveRDS(acs, file.path(proc_dir, "acs5_2022_single_mom_county.rds"))

# ---- Housing -----------------------------------------------------------------
# HUD Fair Market Rents: one row per county (New England towns combined, weighted by population)
fmr <- clean_hud_fmr(file.path(raw_dir, "hud_fmr_fy2022.xlsx"), ct_xwalk = ct_xwalk)
saveRDS(fmr, file.path(proc_dir, "fmr_fy2022.rds"))

# HUD Small Area Fair Market Rents: ZIP-code rents averaged to counties, weighted by single-mother renters
safmr_zip <- clean_hud_safmr(file.path(raw_dir, "hud_safmr_fy2022.xlsx"))
safmr <- county_safmr(
  safmr_zip,
  rel_path     = file.path(raw_dir, "census_zcta520_county20_rel.txt"),
  zcta_renters = readRDS(file.path(raw_dir, "acs5_2022_renters_zcta_single_mom.rds")),
  area_codes   = hud_area_codes(file.path(raw_dir, "hud_fmr_fy2022.xlsx")),
  ct_xwalk     = ct_xwalk
)
saveRDS(safmr, file.path(proc_dir, "safmr_fy2022_county.rds"))

# ACS rents and tenure
acs_housing <- readRDS(file.path(raw_dir, "acs5_2022_housing_county.rds")) |>
  select(-NAME)
saveRDS(acs_housing, file.path(proc_dir, "acs5_2022_housing_county.rds"))

# ---- Minimum wage ------------------------------------------------------------
mw <- readRDS(file.path(raw_dir, "fred_minwage_2022.rds"))

federal_2022 <- mw$federal |>
  filter(format(date, "%Y") == as.character(target_year)) |>
  pull(value)

minwage <- tibble(state = mw$states) |>
  left_join(
    mw$state |>
      filter(format(date, "%Y") == as.character(target_year)) |>
      select(state, state_minwage = value),
    by = "state"
  ) |>
  mutate(
    federal_minwage   = federal_2022,
    # States with no minimum, or one below the federal rate, fall back to $7.25
    effective_minwage = pmax(coalesce(state_minwage, 0), federal_minwage),
    no_state_minimum  = is.na(state_minwage) | state_minwage == 0
  ) |>
  left_join(state_lookup, by = "state")

# Hand-entered rates for 2022 (data/sources/minwage/README.md): a state row replaces the FRED
# value (California: FRED gives the small-employer rate), the rest are regional and local rates
local_minwage <- read.csv(here("data", "sources", "minwage", "local_minwage_2022.csv"),
                          colClasses = c(geoid = "character"))
state_override <- local_minwage |> filter(scope == "state") |> select(state, override = rate)
minwage <- minwage |>
  left_join(state_override, by = "state") |>
  mutate(effective_minwage = coalesce(override, effective_minwage)) |>
  select(-override)

saveRDS(minwage, file.path(proc_dir, "minwage_2022.rds"))

# County minimum wage: state rate adjusted for regional and local rates, weighted by population
subcounty_pop <- read_subcounty_pop(file.path(raw_dir, "census_subcounty_est2022.csv"))
minwage_county <- build_county_minwage(
  counties    = distinct(as_tibble(if (inherits(acs, "sf")) st_drop_geometry(acs) else acs), GEOID, state, state_name),
  state_rates = minwage,
  local       = local_minwage,
  pop         = subcounty_pop
)
saveRDS(minwage_county, file.path(proc_dir, "minwage_county_2022.rds"))
message("County minimum wage: ", sum(minwage_county$local_minwage_share > 0, na.rm = TRUE),
        " counties with a local or regional rate above the state's")

message("Cleaned: ", nrow(childcare), " childcare counties, ",
        nrow(acs), " ACS counties, ", nrow(fmr), " Fair Market Rent counties (",
        sum(fmr$fmr_rows > 1), " combined from New England towns), ",
        nrow(safmr_zip), " Small Area FMR ZIP codes covering ", sum(safmr$safmr_coverage >= 0.9, na.rm = TRUE),
        " counties, ", nrow(minwage), " states")
