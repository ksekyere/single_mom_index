# utils_budget.R
# Helpers for the basic-needs budget of a single mother with one infant (2022).
# The method follows the Economic Policy Institute's Family Budget Calculator, with every
# input taken from public data for 2022 and the health care costs worked out under five
# coverage scenarios. Used by 04_build_budget.R.
#
#   read_cbsa_counties()   county -> metro area (CBSA) from OMB's delineation file
#   read_rpp()             BEA Regional Price Parities for metro areas and states
#   county_prices()        goods price level and IRS transport costs for each county
#   food_cost()            USDA Low-Cost Food Plan for a woman 19-50 and a 1-year-old
#   meps_oop()             average out-of-pocket health spending from MEPS 2022
#   health_scenarios()     health care cost under six coverage scenarios
#   taxsim_2022()          federal and state income tax and payroll tax (NBER TAXSIM)

library(dplyr)
library(stringr)
library(readxl)

# ---- Constants -----------------------------------------------------------------------
# HHS poverty guidelines for a household of two (mother and infant).
#   2022 guidelines decide Medicaid and CHIP eligibility in 2022.
#   2021 guidelines decide marketplace tax credits for 2022 coverage.
FPL_2 <- tibble(
  fpl_region = c("contiguous", "AK", "HI"),
  fpl_2022   = c(18310, 22890, 21060),
  fpl_2021   = c(17420, 21770, 20040)
)

# Expected contribution toward the benchmark plan in 2022, as a share of income, under the
# American Rescue Plan Act: 0% up to 150% of poverty, rising in straight lines between these points.
ARPA_POINTS <- tibble(pct_fpl = c(0, 150, 200, 250, 300, 400),
                      share   = c(0, 0, 0.02, 0.04, 0.06, 0.085))
arpa_share <- function(pct_fpl) approx(ARPA_POINTS$pct_fpl, ARPA_POINTS$share, xout = pct_fpl, rule = 2)$y

# The original ACA schedule, in force again from 2026 after the American Rescue Plan rates
# expired at the end of 2025 (IRS Rev. Proc. 2025-25, 2026 applicable percentages). The share
# rises in straight lines within each band; above 400% of poverty there is no tax credit.
aca_2026_share <- function(pct_fpl) {
  lin <- function(x, x0, x1, y0, y1) y0 + (x - x0) / (x1 - x0) * (y1 - y0)
  case_when(
    pct_fpl < 133 ~ 0.0210,
    pct_fpl < 150 ~ lin(pct_fpl, 133, 150, 0.0314, 0.0419),
    pct_fpl < 200 ~ lin(pct_fpl, 150, 200, 0.0419, 0.0660),
    pct_fpl < 250 ~ lin(pct_fpl, 200, 250, 0.0660, 0.0844),
    pct_fpl < 300 ~ lin(pct_fpl, 250, 300, 0.0844, 0.0996),
    TRUE          ~ 0.0996
  )
}

# Federal default age curve for marketplace premiums (relative to age 21 = 1.000).
AGE_FACTOR <- c(child_0_14 = 0.765, age_30 = 1.135, age_40 = 1.278)

# IRS 2022 transportation standards (national items, monthly)
IRS_OWNERSHIP_ONE_CAR <- 588
IRS_PUBLIC_TRANSPORT  <- 242

CENSUS_REGION <- c(
  CT = "Northeast", ME = "Northeast", MA = "Northeast", NH = "Northeast", NJ = "Northeast",
  NY = "Northeast", PA = "Northeast", RI = "Northeast", VT = "Northeast",
  IL = "Midwest", IN = "Midwest", IA = "Midwest", KS = "Midwest", MI = "Midwest", MN = "Midwest",
  MO = "Midwest", NE = "Midwest", ND = "Midwest", OH = "Midwest", SD = "Midwest", WI = "Midwest",
  AK = "West", AZ = "West", CA = "West", CO = "West", HI = "West", ID = "West", MT = "West",
  NV = "West", NM = "West", OR = "West", UT = "West", WA = "West", WY = "West"
)   # every other state and DC is South

# ---- Metro areas and price levels ----------------------------------------------------
# OMB's List 1 (county to CBSA). The header row is found by name, so older and newer files work.
read_cbsa_counties <- function(path) {
  raw <- read_excel(path, col_names = FALSE, col_types = "text", .name_repair = "minimal")
  hdr <- which(apply(raw, 1, \(r) any(str_detect(coalesce(r, ""), "^CBSA Code$"))))[1]
  if (is.na(hdr)) stop("Delineation file: no 'CBSA Code' header row found in ", path)
  d <- read_excel(path, skip = hdr - 1, col_types = "text")
  pick <- function(p) { h <- grep(p, names(d), value = TRUE, ignore.case = TRUE); if (!length(h)) stop("Delineation file: no column like '", p, "'"); h[1] }
  d |>
    transmute(
      cbsa_code  = .data[[pick("^CBSA Code")]],
      cbsa_type  = .data[[pick("Metropolitan/Micropolitan")]],
      GEOID      = paste0(str_pad(.data[[pick("FIPS State")]], 2, pad = "0"),
                          str_pad(.data[[pick("FIPS County")]], 3, pad = "0"))
    ) |>
    filter(!is.na(cbsa_code), str_detect(cbsa_type, "Metropolitan")) |>
    select(GEOID, cbsa_code)
}

# BEA Regional Price Parities (CSV inside BEA's MARPP or SARPP zip). Returns one row per area
# with the 2022 goods index (line 2) and all-items index (line 1).
read_rpp <- function(zip_path, year = "2022") {
  tmp <- tempfile(); dir.create(tmp)
  unzip(zip_path, exdir = tmp)
  csv <- list.files(tmp, pattern = "^(MARPP|SARPP)_.*\\.csv$", full.names = TRUE)[1]
  if (is.na(csv)) stop("No MARPP or SARPP CSV inside ", zip_path)
  d <- read.csv(csv, colClasses = "character", check.names = FALSE, strip.white = TRUE)
  d <- d[!is.na(d$LineCode) & d$LineCode %in% c("1", "2"), ]
  d |>
    transmute(geo = str_remove_all(GeoFIPS, '[" ]'), line = LineCode,
              value = suppressWarnings(as.numeric(.data[[year]]))) |>
    tidyr::pivot_wider(names_from = line, values_from = value, names_prefix = "rpp_") |>
    rename(rpp_all = rpp_1, rpp_goods = rpp_2)
}

# Goods price level (relative to the U.S. goods level, so 1.00 = national average prices) and
# IRS car operating cost for each county.
#   Metro counties: their metro area's goods RPP; IRS operating cost of their metro area if
#   the IRS lists it, otherwise of their Census region.
#   Non-metro counties: their state's goods RPP (BEA no longer publishes non-metro parts of
#   states) and their region's operating cost.
county_prices <- function(counties, cbsa, rpp_msa, rpp_state, irs) {
  irs_msa <- irs |>
    filter(cbsa_codes != "") |>
    tidyr::separate_rows(cbsa_codes, sep = ";") |>
    transmute(cbsa_code = cbsa_codes, irs_area = area, operating_msa = operating_one_car_monthly)
  irs_region <- irs |>
    filter(cbsa_codes == "") |>
    transmute(region, operating_region = operating_one_car_monthly)

  counties |>
    mutate(region = coalesce(unname(CENSUS_REGION[state]), "South")) |>
    left_join(cbsa, by = "GEOID", relationship = "many-to-one") |>
    left_join(transmute(rpp_msa, cbsa_code = geo, rpp_goods_msa = rpp_goods), by = "cbsa_code") |>
    left_join(transmute(rpp_state, state_code = str_sub(geo, 1, 2), rpp_goods_state = rpp_goods),
              by = "state_code") |>
    left_join(irs_msa, by = "cbsa_code") |>
    left_join(irs_region, by = "region") |>
    mutate(
      metro              = !is.na(cbsa_code),
      # BEA's goods index is not exactly 100 for the U.S.; divide by the U.S. value so food
      # costs are scaled relative to national goods prices
      rpp_goods          = coalesce(rpp_goods_msa, rpp_goods_state) /
                           rpp_msa$rpp_goods[rpp_msa$geo == "00000"],
      rpp_source         = if_else(!is.na(rpp_goods_msa), "metro area", "state"),
      operating_one_car  = coalesce(operating_msa, operating_region),
      irs_area           = coalesce(irs_area, paste(region, "Region"))
    )
}

# ---- Food -----------------------------------------------------------------------------
# USDA Low-Cost Food Plan, monthly, June 2022, mainland U.S. The plan has no age below 1, so
# the 1-year-old cost stands in for the infant. USDA adds 10% for two-person households.
food_cost <- function(path, year = 2022, month = "June") {
  d <- read_excel(path, sheet = grep("Low-Cost", excel_sheets(path), value = TRUE)[1])
  get <- function(grp, ag) {
    v <- d |> filter(year == !!year, month == !!month, frequency == "Monthly",
                     group == grp, age == ag) |> pull(cost)
    if (length(v) != 1) stop("Food plan: expected one value for ", grp, " ", ag, ", found ", length(v))
    v
  }
  monthly <- (get("Female", "19-50 years") + get("Child", "1 year")) * 1.10
  list(annual_national = monthly * 12, female_19_50 = get("Female", "19-50 years"),
       child_1 = get("Child", "1 year"))
}

# ---- Health care -------------------------------------------------------------------------
# Average out-of-pocket spending in 2022 (MEPS full-year file HC-243), weighted.
#   Women 19-44 and children 0-5, by full-year coverage: any private (INSCOV22 = 1),
#   public only (2), uninsured (3). Means include people who spent nothing.
meps_oop <- function(path) {
  m <- haven::read_dta(path, col_select = c("AGE22X", "SEX", "INSCOV22", "TOTSLF22", "PERWT22F"))
  m <- m |> mutate(across(everything(), as.numeric)) |> filter(PERWT22F > 0, AGE22X >= 0)
  avg <- function(rows) weighted.mean(m$TOTSLF22[rows], m$PERWT22F[rows])
  women <- m$SEX == 2 & m$AGE22X >= 19 & m$AGE22X <= 44
  kids  <- m$AGE22X <= 5
  tibble(
    oop_adult_private = avg(women & m$INSCOV22 == 1),
    oop_adult_public  = avg(women & m$INSCOV22 == 2),
    oop_adult_uninsured = avg(women & m$INSCOV22 == 3),
    oop_child_private = avg(kids & m$INSCOV22 == 1),
    oop_child_public  = avg(kids & m$INSCOV22 == 2)
  )
}

# Health care cost for a mother (30) and an infant at the county's median single-mother income.
# Six scenarios:
#   sticker      no public help: benchmark silver premiums for both, private out-of-pocket
#   credits      marketplace tax credits only, no Medicaid or CHIP
#   standard     2022 rules: infant on Medicaid/CHIP if eligible; mother on Medicaid if under
#                the state's limit for parents (138% of poverty in expansion states), otherwise
#                the marketplace with a tax credit; below 100% of poverty in a non-expansion
#                state she falls in the coverage gap and the cost shown is the full premium
#   postpartum   standard, but the mother keeps pregnancy-related Medicaid up to the state's
#                pregnancy limit where the state had 12-month postpartum coverage in 2022
#   continuous   standard, but a mother covered during pregnancy keeps Medicaid all year,
#                as under the 2022 pandemic continuous-coverage rule
#   expired      standard, but with the 2026 tax credit schedule after the American Rescue Plan
#                rates expired: higher expected contributions and no credit above 400% of
#                poverty. Incomes and premiums stay at 2022 levels, so the difference from
#                standard is the policy change alone.
# Puerto Rico has no marketplace and its own Medicaid rules, so it is left missing.
health_scenarios <- function(df, oop) {
  df |>
    cross_join(oop) |>
    mutate(
      fpl_region = case_when(state == "AK" ~ "AK", state == "HI" ~ "HI", TRUE ~ "contiguous")
    ) |>
    left_join(FPL_2, by = "fpl_region") |>
    mutate(
      pct_fpl_2022 = income / fpl_2022 * 100,     # Medicaid and CHIP
      pct_fpl_2021 = income / fpl_2021 * 100,     # marketplace tax credit
      contribution = arpa_share(pct_fpl_2021) * income,
      premium_mother = benchmark_40yo_monthly * 12 * AGE_FACTOR[["age_30"]] / AGE_FACTOR[["age_40"]],
      premium_infant = benchmark_40yo_monthly * 12 * AGE_FACTOR[["child_0_14"]] / AGE_FACTOR[["age_40"]],
      credit_ok      = pct_fpl_2021 >= 100,
      contribution_2026 = aca_2026_share(pct_fpl_2021) * income,
      credit_ok_2026    = pct_fpl_2021 >= 100 & pct_fpl_2021 <= 400,

      infant_public   = pct_fpl_2022 <= infant_limit_pct_fpl,
      mother_medicaid = pct_fpl_2022 <= parent_limit_pct_fpl,
      mother_preg     = pct_fpl_2022 <= pmax(parent_limit_pct_fpl, pregnant_limit_pct_fpl),
      mother_postpartum = mother_medicaid | (coalesce(postpartum_12m_2022, 0) == 1 & mother_preg)
    ) |>
    mutate(
      # 1. Sticker price
      health_sticker = premium_mother + premium_infant + oop_adult_private + oop_child_private,
      # 2. Tax credits only
      health_credits = if_else(credit_ok, pmin(premium_mother + premium_infant, contribution),
                               premium_mother + premium_infant) +
                       oop_adult_private + oop_child_private,
      # 3-5. Medicaid/CHIP rules, differing only in when the mother is on Medicaid
      health_standard   = .cover(mother_medicaid,   infant_public, credit_ok, contribution, premium_mother, premium_infant,
                                 oop_adult_private, oop_adult_public, oop_child_private, oop_child_public),
      health_postpartum = if_else(is.na(postpartum_12m_2022), NA_real_,
                          .cover(mother_postpartum, infant_public, credit_ok, contribution, premium_mother, premium_infant,
                                 oop_adult_private, oop_adult_public, oop_child_private, oop_child_public)),
      health_continuous = .cover(mother_preg,       infant_public, credit_ok, contribution, premium_mother, premium_infant,
                                 oop_adult_private, oop_adult_public, oop_child_private, oop_child_public),
      # 6. Standard rules after the larger tax credits expired. Above 400% of poverty there is
      #    no credit, so .cover() charges the full premium, the same as in the coverage gap.
      health_expired    = .cover(mother_medicaid,   infant_public, credit_ok_2026, contribution_2026, premium_mother, premium_infant,
                                 oop_adult_private, oop_adult_public, oop_child_private, oop_child_public),
      mother_coverage_standard = case_when(
        mother_medicaid ~ "Medicaid",
        credit_ok       ~ "marketplace with tax credit",
        TRUE            ~ "coverage gap"
      ),
      coverage_gap_standard = mother_coverage_standard == "coverage gap",
      infant_coverage = if_else(infant_public, "Medicaid/CHIP", "marketplace"),
      across(starts_with("health_"), \(x) if_else(state == "PR", NA_real_, x)),
      mother_coverage_standard = if_else(state == "PR", NA_character_, mother_coverage_standard),
      coverage_gap_standard    = if_else(state == "PR", NA, coverage_gap_standard)
    )
}

# One scenario's cost, given whether the mother and infant have public coverage.
# Whoever is not on Medicaid/CHIP buys the benchmark plan; with a tax credit the family pays
# the expected contribution (or the premium, if lower); without one (coverage gap) the full premium.
.cover <- function(mother_pub, infant_pub, credit_ok, contribution, pm, pi,
                   oop_ap, oop_au, oop_cp, oop_cu) {
  market_premium <- if_else(mother_pub, 0, pm) + if_else(infant_pub, 0, pi)
  paid <- case_when(
    market_premium == 0 ~ 0,
    credit_ok ~ pmin(market_premium, contribution),
    TRUE      ~ market_premium                       # coverage gap: no tax credit
  )
  paid + if_else(mother_pub, oop_au, oop_ap) + if_else(infant_pub, oop_cu, oop_cp)
}

# ---- Taxes ----------------------------------------------------------------------------------
# Federal and state income tax and the employee share of payroll tax for a head of household
# with one young child, earning the county's median single-mother income as wages, with infant
# center care as child care expenses (for the child and dependent care credit). Federal income
# tax is net of refundable credits (EITC, child tax credit), so it can be negative.
# TAXSIM's fica is the employer plus employee share; the employee share is half.
# The calculation runs on NBER's servers through the usincometaxes package; results are cached.
taxsim_2022 <- function(df, cache_path) {
  input <- df |>
    filter(!is.na(income), state != "PR") |>
    transmute(state, pwages = round(income), childcare = round(coalesce(annual_center_infant, 0))) |>
    distinct() |>
    # TAXSIM reads a dependent age of 0 as "no dependent", so the infant is entered as 1;
    # the 2022 EITC, child tax credit and child care credit treat ages 0 and 1 the same way.
    # mstat "single" with a dependent is filed as head of household.
    mutate(taxsimid = row_number(), year = 2022, mstat = "single", page = 30,
           depx = 1, age1 = 1)
  if (file.exists(cache_path)) {
    cached <- readRDS(cache_path)
    if (identical(cached$input, input)) return(cached$output)
  }
  res <- usincometaxes::taxsim_calculate_taxes(input, return_all_information = TRUE)
  out <- input |>
    left_join(res, by = "taxsimid") |>
    transmute(state, pwages, childcare,
              federal_income_tax = fiitax, state_income_tax = siitax,
              payroll_tax = fica / 2,
              eitc = v25_eitc,
              child_tax_credit = v22_child_tax_credit_adjusted + v23_child_tax_credit_refundable,
              child_care_credit = v24_child_care_credit,
              net_taxes = federal_income_tax + state_income_tax + payroll_tax)
  saveRDS(list(input = input, output = out), cache_path)
  out
}
