# 01_download.R
# Download raw data for the Single Mom Index. Nothing is cleaned here; every
# source is saved untouched in data/raw/ so the cleaning step can be rerun offline.
#
# Keys (set once, never in this script):
#   Census: tidycensus::census_api_key("YOUR_KEY", install = TRUE)
#   FRED:   add FRED_API_KEY=YOUR_KEY to ~/.Renviron

library(dplyr)
library(purrr)
library(readxl)
library(here)
library(tidycensus)
library(fredr)

raw_dir <- here("data", "raw")
dir.create(raw_dir, recursive = TRUE, showWarnings = FALSE)

# ---- Childcare prices (DOL National Database of Childcare Prices) ----------
download_file_once <- function(url, filename) {
  dest <- file.path(raw_dir, filename)
  if (!file.exists(dest)) {
    download.file(url, destfile = dest, mode = "wb", method = "libcurl",
                  headers = c("User-Agent" = "Mozilla/5.0"))
  }
  dest
}

download_file_once(
  url      = "https://www.dol.gov/sites/dolgov/files/WB/NDCP2022.xlsx",
  filename = "ndcp_2008_2022.xlsx"
)

# ---- ACS 2018–2022 5-year: single-mother families, poverty, income ---------
single_mom_vars <- c(
  families_total                             = "B11003_001",
  single_mom_families                        = "B11003_015",
  single_mom_kids_under_18                   = "B11003_016",
  single_mom_kids_under_6_only               = "B11003_017",
  single_mom_kids_under_6_and_6_17           = "B11003_018",
  single_mom_kids_6_17_only                  = "B11003_019",
  single_mom_no_kids_under_18                = "B11003_020",
  pov_below_single_mom                       = "B17010_016",
  pov_below_single_mom_kids_under_18         = "B17010_017",
  pov_below_single_mom_kids_under_5_only     = "B17010_018",
  pov_below_single_mom_kids_under_5_and_5_17 = "B17010_019",
  pov_below_single_mom_kids_5_17_only        = "B17010_020",
  pov_below_single_mom_no_kids_under_18      = "B17010_021",
  pov_above_single_mom                       = "B17010_036",
  pov_above_single_mom_kids_under_18         = "B17010_037",
  pov_above_single_mom_kids_under_5_only     = "B17010_038",
  pov_above_single_mom_kids_under_5_and_5_17 = "B17010_039",
  pov_above_single_mom_kids_5_17_only        = "B17010_040",
  pov_above_single_mom_no_kids_under_18      = "B17010_041",
  med_income_single_mom                      = "B19126_009",
  med_income_single_mom_kids_under_18        = "B19126_010",
  med_income_single_mom_no_kids_under_18     = "B19126_011"
)

acs_file <- file.path(raw_dir, "acs5_2022_single_mom_county.rds")
if (!file.exists(acs_file)) {
  acs <- get_acs(
    geography = "county",
    variables = single_mom_vars,
    year      = 2022,
    survey    = "acs5",
    output    = "wide",
    geometry  = TRUE
  )
  saveRDS(acs, acs_file)
}

# ---- Housing: HUD Fair Market Rents, FY2022 ---------------------------------
# County-level file, revised April 2022. FY2022 runs October 2021 to September 2022,
# the closest match to the 2022 study year.
fmr_file <- file.path(raw_dir, "hud_fmr_fy2022.xlsx")
if (!file.exists(fmr_file)) {
  tryCatch(
    download_file_once(
      url      = "https://www.huduser.gov/portal/datasets/fmr/fmr2022/FY22_FMRs_revised.xlsx",
      filename = "hud_fmr_fy2022.xlsx"
    ),
    error = function(e) {
      if (file.exists(fmr_file)) file.remove(fmr_file)   # don't keep a partial download
      message("Could not download the HUD Fair Market Rent file (", conditionMessage(e), ").\n",
              "Download FY22_FMRs_revised.xlsx in a browser from ",
              "https://www.huduser.gov/portal/datasets/fmr.html and save it as ", fmr_file)
    }
  )
}

# ---- Housing: HUD Small Area Fair Market Rents, FY2022 ----------------------
# Fair Market Rents by ZIP code inside metro areas. Used to give each metro county its own
# rent instead of one rent for the whole metro area (see utils_housing.R).
safmr_file <- file.path(raw_dir, "hud_safmr_fy2022.xlsx")
if (!file.exists(safmr_file)) {
  tryCatch(
    download_file_once(
      url      = "https://www.huduser.gov/portal/datasets/fmr/fmr2022/fy2022_safmrs_revised.xlsx",
      filename = "hud_safmr_fy2022.xlsx"
    ),
    error = function(e) {
      if (file.exists(safmr_file)) file.remove(safmr_file)
      message("Could not download the HUD Small Area Fair Market Rent file (", conditionMessage(e), ").\n",
              "Download the FY2022 Small Area FMR Excel file in a browser from ",
              "https://www.huduser.gov/portal/datasets/fmr.html and save it as ", safmr_file)
    }
  )
}

# ZIP code tabulation areas (ZCTAs) to counties: Census 2020 relationship file. A ZCTA can
# cross county lines; the file gives the land area of each ZCTA-county piece.
zcta_county_file <- file.path(raw_dir, "census_zcta520_county20_rel.txt")
if (!file.exists(zcta_county_file)) {
  tryCatch(
    download_file_once(
      url      = "https://www2.census.gov/geo/docs/maps-data/data/rel2020/zcta520/tab20_zcta520_county20_natl.txt",
      filename = "census_zcta520_county20_rel.txt"
    ),
    error = function(e) {
      if (file.exists(zcta_county_file)) file.remove(zcta_county_file)
      message("Could not download the Census ZCTA-county relationship file (", conditionMessage(e), ").\n",
              "Download tab20_zcta520_county20_natl.txt from ",
              "https://www.census.gov/geographies/reference-files/time-series/geo/relationship-files.html ",
              "and save it as ", zcta_county_file)
    }
  )
}

# Single-mother renter households by ZCTA (ACS 2018–2022), to weight ZIP rents within each
# county toward where single mothers who rent live. All renter households are kept as a
# fallback for counties whose ZCTAs show no single-mother renters.
acs_zcta_file <- file.path(raw_dir, "acs5_2022_renters_zcta_single_mom.rds")
if (!file.exists(acs_zcta_file)) {
  acs_zcta <- get_acs(
    geography = "zcta",
    variables = c(renter_households        = "B25003_003",   # all renter households
                  renter_single_mom_kids   = "B25115_025"),  # renter, female householder, own children under 18
    year      = 2022,
    survey    = "acs5",
    output    = "wide"
  )
  saveRDS(acs_zcta, acs_zcta_file)
}

# ---- Housing: ACS 2018–2022 rents and tenure of single-mother households ----
housing_vars <- c(
  median_rent_all        = "B25064_001",   # median gross rent, all renter units
  median_rent_2br        = "B25031_004",   # median gross rent, 2 bedrooms
  median_rent_3br        = "B25031_005",   # median gross rent, 3 bedrooms
  owner_single_mom_kids  = "B25115_012",   # owner occupied, female householder, own children under 18
  renter_single_mom_kids = "B25115_025"    # renter occupied, female householder, own children under 18
)

acs_housing_file <- file.path(raw_dir, "acs5_2022_housing_county.rds")
if (!file.exists(acs_housing_file)) {
  acs_housing <- get_acs(
    geography = "county",
    variables = housing_vars,
    year      = 2022,
    survey    = "acs5",
    output    = "wide"
  )
  saveRDS(acs_housing, acs_housing_file)
}

# ---- Connecticut towns, to link old counties to 2022 planning regions -------
# The 2021 ACS lists towns under the old counties, the 2022 ACS under the planning regions.
ct_towns_file <- file.path(raw_dir, "acs5_ct_towns_2021_2022.rds")
if (!file.exists(ct_towns_file)) {
  ct_towns <- lapply(c(`2021` = 2021, `2022` = 2022), \(yr) get_acs(
    geography = "county subdivision",
    state     = "CT",
    variables = c(pop = "B01003_001"),
    year      = yr,
    survey    = "acs5",
    output    = "wide"
  ))
  saveRDS(ct_towns, ct_towns_file)
}

# ---- Minimum wage (FRED, from US Dept. of Labor) ----------------------------
minwage_file <- file.path(raw_dir, "fred_minwage_2022.rds")
if (!file.exists(minwage_file)) {
  states <- c(state.abb, "DC")

  state_mw <- map_dfr(states, \(st) {
    tryCatch(
      fredr(series_id = paste0("STTMINWG", st),
            observation_start = as.Date("2022-01-01")) |>
        mutate(state = st),
      error = function(e) NULL          # states with no state minimum wage
    )
  })

  federal_mw <- fredr("STTMINWGFG", observation_start = as.Date("2022-01-01"))

  saveRDS(list(state = state_mw, federal = federal_mw, states = states), minwage_file)
}

# ---- Childcare price index (Bureau of Labor Statistics) ----------------------
# Used to bring childcare prices from 2019-2021 up to 2022 dollars for counties whose latest
# NDCP price is older than 2022 (02_clean.R). Tries, in order: day care and preschool
# (CUUR0000SEEB03) from FRED, the same series from the BLS public API (no key needed), and
# only then the broader tuition, other school fees and childcare index (CUUR0000SEEB) from FRED.
# Each failed attempt prints its reason.
cpi_file <- file.path(raw_dir, "fred_cpi_childcare.rds")
if (!file.exists(cpi_file)) {
  from_fred <- function(sid) {
    fredr(series_id = sid,
          observation_start = as.Date("2015-01-01"),
          observation_end   = as.Date("2022-12-01")) |>
      transmute(date, series_id, value)
  }
  from_bls <- function(sid) {
    # The year range has to be sent as a POST request; a plain GET returns only the latest years
    r <- httr::POST("https://api.bls.gov/publicAPI/v1/timeseries/data/",
                    body = list(seriesid = list(sid), startyear = "2015", endyear = "2022"),
                    encode = "json")
    res <- jsonlite::fromJSON(httr::content(r, as = "text", encoding = "UTF-8"))
    if (!identical(res$status, "REQUEST_SUCCEEDED")) stop(paste(unlist(res$message), collapse = " "))
    d <- res$Results$series$data[[1]]
    d <- d[grepl("^M(0[1-9]|1[0-2])$", d$period), ]
    # BLS marks months it could not collect with "-": keep them as missing, without a warning
    data.frame(date = as.Date(paste0(d$year, "-", substr(d$period, 2, 3), "-01")),
               series_id = sid, value = suppressWarnings(as.numeric(d$value)))
  }
  # A download only counts if it covers the years 02_clean.R needs
  covers_years <- function(d) {
    ok <- d[!is.na(d$value), ]
    all(2019:2022 %in% as.integer(format(ok$date, "%Y")))
  }
  # The exact series first (FRED, then BLS); the broader index, which includes college
  # tuition, only as a last resort
  attempts <- list(
    list(src = "FRED", sid = "CUUR0000SEEB03", fn = from_fred),
    list(src = "BLS",  sid = "CUUR0000SEEB03", fn = from_bls),
    list(src = "FRED", sid = "CUUR0000SEEB",   fn = from_fred)
  )
  cpi <- NULL
  for (a in attempts) {
    cpi <- tryCatch(a$fn(a$sid), error = function(e) {
      message(a$src, " ", a$sid, " failed: ", conditionMessage(e)); NULL
    })
    if (!is.null(cpi) && nrow(cpi) > 0 && !covers_years(cpi)) {
      message(a$src, " ", a$sid, " failed: the download does not cover 2019-2022")
      cpi <- NULL
    }
    if (!is.null(cpi) && nrow(cpi) > 0) {
      message("Childcare price index: ", a$sid, " from ", a$src)
      break
    }
  }
  if (is.null(cpi) || nrow(cpi) == 0) stop("Could not download a childcare price index (see the messages above).")
  saveRDS(cpi, cpi_file)
}

# ---- City and county populations, to weight local minimum wages --------------
# Census Bureau subcounty estimates, Vintage 2022 (July 1, 2022 populations of incorporated
# places, split by county, and of counties). No API key needed.
subcounty_file <- file.path(raw_dir, "census_subcounty_est2022.csv")
if (!file.exists(subcounty_file)) {
  tryCatch(
    download_file_once(
      url      = "https://www2.census.gov/programs-surveys/popest/datasets/2020-2022/cities/totals/sub-est2022.csv",
      filename = "census_subcounty_est2022.csv"
    ),
    error = function(e) {
      if (file.exists(subcounty_file)) file.remove(subcounty_file)
      message("Could not download the Census subcounty population file (", conditionMessage(e), ").\n",
              "Download sub-est2022.csv (Incorporated Places and Minor Civil Divisions dataset) from ",
              "https://www.census.gov/data/datasets/time-series/demo/popest/2020s-total-cities-and-towns.html ",
              "and save it as ", subcounty_file)
    }
  )
}

# ---- Basic-needs budget (04_build_budget.R) ----------------------------------
# Each file is downloaded once. If a site blocks the download, the message says where to get
# the file by hand and what to name it.
download_or_explain <- function(url, filename, page) {
  dest <- file.path(raw_dir, filename)
  if (file.exists(dest)) return(invisible(dest))
  tryCatch(download_file_once(url, filename), error = function(e) {
    if (file.exists(dest)) file.remove(dest)
    message("Could not download ", filename, " (", conditionMessage(e), ").\n",
            "Download it in a browser from ", page, " and save it as ", dest)
  })
  invisible(dest)
}

# USDA Low-Cost Food Plan, all months since 2007 (USDA renames the file as months are added;
# if the link breaks, take the current Low-Cost Excel file from the page below)
download_or_explain(
  "https://www.fna.usda.gov/sites/default/files/resource-files/usda-lowcostplan-sept2007-oct2026.xlsx",
  "usda_lowcost_food_plan.xlsx",
  "https://www.fna.usda.gov/research/cnpp/usda-food-plans/cost-food-monthly-reports")

# BEA Regional Price Parities: metro areas (MARPP) and states (SARPP)
download_or_explain("https://apps.bea.gov/regional/zip/MARPP.zip", "bea_marpp.zip",
                    "https://apps.bea.gov/regional/downloadzip.cfm")
download_or_explain("https://apps.bea.gov/regional/zip/SARPP.zip", "bea_sarpp.zip",
                    "https://apps.bea.gov/regional/downloadzip.cfm")

# OMB metro area delineation, July 2023 (the definitions BEA's price parities use)
download_or_explain(
  "https://www2.census.gov/programs-surveys/metro-micro/geographies/reference-files/2023/delineation-files/list1_2023.xlsx",
  "omb_list1_2023.xlsx",
  "https://www.census.gov/geographies/reference-files/time-series/demo/metro-micro/delineation-files.html")

# Medical Expenditure Panel Survey 2022, full-year consolidated file (HC-243, Stata format)
meps_file <- file.path(raw_dir, "meps_h243.dta")
if (!file.exists(meps_file)) {
  zip_dest <- download_or_explain("https://meps.ahrq.gov/mepsweb/data_files/pufs/h243/h243dta.zip",
                                  "meps_h243_dta.zip",
                                  "https://meps.ahrq.gov/mepsweb/data_stats/download_data_files_detail.jsp?cboPufNumber=HC-243")
  if (file.exists(zip_dest)) {
    inside <- unzip(zip_dest, list = TRUE)$Name
    dta <- inside[grepl("\\.dta$", inside, ignore.case = TRUE)][1]
    unzip(zip_dest, files = dta, exdir = raw_dir)
    file.rename(file.path(raw_dir, dta), meps_file)
  }
}

message("Downloads complete: ", paste(list.files(raw_dir), collapse = ", "))
