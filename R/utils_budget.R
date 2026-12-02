# utils_budget.R
# Helpers for the basic-needs budget of single mothers (2022): the original budget for a mother
# with one infant, and a blended budget across the three family types the Census counts
# (children under 6 only, under 6 and 6-17, 6-17 only). The method follows the Economic Policy
# Institute's Family Budget Calculator, with every input taken from public data for 2022 and the
# health care costs worked out under coverage scenarios. Used by 04_build_budget.R.
#
#   read_cbsa_counties()   county -> metro area (CBSA) from OMB's delineation file
#   read_rpp()             BEA Regional Price Parities for metro areas and states
#   county_prices()        goods price level and IRS transport costs for each county
#   food_cost()            USDA Low-Cost Food Plan for a woman 19-50 and children by age
#   meps_oop()             average out-of-pocket health spending from MEPS 2022
#   health_scenarios()     health care cost for mother and infant under six coverage scenarios
#   FAMILY_TYPES           the three family types of the blended budget
#   health_family()        health care cost for any family type under four scenarios
#   taxsim_2022()          income and payroll tax for mother and infant (NBER TAXSIM)
#   taxsim_family()        the same for any family type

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
# The same guidelines for households of two and three, for the blended budget
FPL_N <- tibble(
  fpl_region = rep(c("contiguous", "AK", "HI"), each = 2),
  family_size = rep(2:3, 3),
  fpl_2022   = c(18310, 23030, 22890, 28790, 21060, 26490),
  fpl_2021   = c(17420, 21960, 21770, 27450, 20040, 25260)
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
# A child aged 6-17 spread evenly over those ages: 0.765 at 6-14, then 0.833, 0.859 and 0.885
AGE_FACTOR_6_17 <- (9 * 0.765 + 0.833 + 0.859 + 0.885) / 12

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
  # Children by age for the blended budget. A child under 6 is spread evenly over ages 0-5
  # (the 1-year-old cost stands in for age 0); a child 6-17 evenly over ages 6-17, with boys'
  # and girls' costs averaged from age 12. Ages are matched with any kind of dash.
  ages <- d |> filter(year == !!year, month == !!month, frequency == "Monthly") |>
    mutate(age_key = str_replace_all(age, "[\u2013\u2014-]", "-"))
  get2 <- function(grp, ag) {
    v <- ages |> filter(group %in% grp, age_key == ag) |> pull(cost)
    if (!length(v)) stop("Food plan: no ", paste(grp, collapse = "/"), " ", ag,
                         ". Ages in the file: ", paste(unique(ages$age), collapse = ", "))
    mean(v)
  }
  child_under_6 <- (2 * get2("Child", "1 year") + 2 * get2("Child", "2-3 years") +
                    2 * get2("Child", "4-5 years")) / 6
  child_6_17    <- (3 * get2("Child", "6-8 years") + 3 * get2("Child", "9-11 years") +
                    2 * get2(c("Male", "Female"), "12-13 years") +
                    4 * get2(c("Male", "Female"), "14-18 years")) / 12
  list(annual_national = monthly * 12, female_19_50 = get("Female", "19-50 years"),
       child_1 = get("Child", "1 year"),
       child_under_6 = child_under_6, child_6_17 = child_6_17)
}

# Annual food cost at national prices for a family type: USDA adds 10% for two-person and 5%
# for three-person households.
food_family <- function(food, kids_under_6, kids_6_17) {
  size_adj <- c(`2` = 1.10, `3` = 1.05)[as.character(1 + kids_under_6 + kids_6_17)]
  (food$female_19_50 + kids_under_6 * food$child_under_6 + kids_6_17 * food$child_6_17) *
    unname(size_adj) * 12
}

# ---- Health care -------------------------------------------------------------------------
# Average out-of-pocket spending in 2022 (MEPS full-year file HC-243), weighted.
#   Women 19-44 and children 0-5 and 6-17, by full-year coverage: any private (INSCOV22 = 1),
#   public only (2), uninsured (3). Means include people who spent nothing.
meps_oop <- function(path) {
  m <- haven::read_dta(path, col_select = c("AGE22X", "SEX", "INSCOV22", "TOTSLF22", "PERWT22F"))
  m <- m |> mutate(across(everything(), as.numeric)) |> filter(PERWT22F > 0, AGE22X >= 0)
  avg <- function(rows) weighted.mean(m$TOTSLF22[rows], m$PERWT22F[rows])
  women <- m$SEX == 2 & m$AGE22X >= 19 & m$AGE22X <= 44
  kids  <- m$AGE22X <= 5
  older <- m$AGE22X >= 6 & m$AGE22X <= 17
  tibble(
    oop_adult_private = avg(women & m$INSCOV22 == 1),
    oop_adult_public  = avg(women & m$INSCOV22 == 2),
    oop_adult_uninsured = avg(women & m$INSCOV22 == 3),
    oop_child_private = avg(kids & m$INSCOV22 == 1),
    oop_child_public  = avg(kids & m$INSCOV22 == 2),
    oop_child6_private = avg(older & m$INSCOV22 == 1),
    oop_child6_public  = avg(older & m$INSCOV22 == 2)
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

# ---- Blended budget: family types ------------------------------------------------------------
# The Census (ACS table B11003) counts single-mother families by the ages of their own children:
# under 6 only, under 6 and 6-17, and 6-17 only. It does not count the children, so each type is
# given the fewest children it can have: one child under 6, one child of each age group, or
# one child 6-17. A child is spread evenly over the ages in its group.
#   case_weight  within a type, the share of child-years in each eligibility case: a child under 6
#                is under 1 for one year in six (infant Medicaid/CHIP limit) and 1-5 for five
#   tax_age1/2   a representative age for TAXSIM (any age under 13 gives the same 2022 credits,
#                except that the child tax credit stops at 17)
FAMILY_TYPES <- tribble(
  ~family_type,        ~kids_under_6, ~kids_6_17, ~case, ~case_weight, ~young_limit,            ~tax_age1, ~tax_age2,
  "under_6_only",      1,             0,          "age_0",   1 / 6,    "infant_limit_pct_fpl",   3,         0,
  "under_6_only",      1,             0,          "age_1_5", 5 / 6,    "child_1_5_limit_pct_fpl", 3,        0,
  "under_6_and_6_17",  1,             1,          "age_0",   1 / 6,    "infant_limit_pct_fpl",   3,         10,
  "under_6_and_6_17",  1,             1,          "age_1_5", 5 / 6,    "child_1_5_limit_pct_fpl", 3,        10,
  "6_17_only",         0,             1,          "none",    1,        NA_character_,            10,        0
) |> mutate(family_size = 1L + kids_under_6 + kids_6_17)

# Health care cost for one family type in one eligibility case, under four scenarios (the
# postpartum and pandemic scenarios are about mothers of infants and stay in the infant budget).
# Expects one row per county and case with income, the state's Medicaid/CHIP limits, the
# benchmark premium, family_size, kids_under_6, kids_6_17 and young_limit.
health_family <- function(df, oop) {
  df |>
    cross_join(oop) |>
    mutate(fpl_region = case_when(state == "AK" ~ "AK", state == "HI" ~ "HI", TRUE ~ "contiguous")) |>
    left_join(FPL_N, by = c("fpl_region", "family_size")) |>
    mutate(
      pct_fpl_2022 = income / fpl_2022 * 100,
      pct_fpl_2021 = income / fpl_2021 * 100,
      contribution      = arpa_share(pct_fpl_2021) * income,
      contribution_2026 = aca_2026_share(pct_fpl_2021) * income,
      credit_ok      = pct_fpl_2021 >= 100,
      credit_ok_2026 = pct_fpl_2021 >= 100 & pct_fpl_2021 <= 400,
      annual_bench   = benchmark_40yo_monthly * 12 / AGE_FACTOR[["age_40"]],
      premium_mother = annual_bench * AGE_FACTOR[["age_30"]],
      premium_young  = annual_bench * AGE_FACTOR[["child_0_14"]],
      premium_older  = annual_bench * AGE_FACTOR_6_17,
      young_lim = case_when(young_limit == "infant_limit_pct_fpl" ~ infant_limit_pct_fpl,
                            young_limit == "child_1_5_limit_pct_fpl" ~ child_1_5_limit_pct_fpl),
      mother_pub = pct_fpl_2022 <= parent_limit_pct_fpl,
      young_pub  = kids_under_6 > 0 & pct_fpl_2022 <= young_lim,
      older_pub  = kids_6_17 > 0 & pct_fpl_2022 <= child_6_18_limit_pct_fpl,
      # premiums and out-of-pocket costs for whoever is in the family
      prem_kids_all = kids_under_6 * premium_young + kids_6_17 * premium_older,
      oop_kids_priv = kids_under_6 * oop_child_private + kids_6_17 * oop_child6_private,
      market_std    = if_else(mother_pub, 0, premium_mother) +
                      kids_under_6 * if_else(young_pub, 0, premium_young) +
                      kids_6_17 * if_else(older_pub, 0, premium_older),
      oop_std       = if_else(mother_pub, oop_adult_public, oop_adult_private) +
                      kids_under_6 * if_else(young_pub, oop_child_public, oop_child_private) +
                      kids_6_17 * if_else(older_pub, oop_child6_public, oop_child6_private),
      health_sticker  = premium_mother + prem_kids_all + oop_adult_private + oop_kids_priv,
      health_credits  = if_else(credit_ok, pmin(premium_mother + prem_kids_all, contribution),
                                premium_mother + prem_kids_all) + oop_adult_private + oop_kids_priv,
      health_standard = .paid(market_std, credit_ok, contribution) + oop_std,
      health_expired  = .paid(market_std, credit_ok_2026, contribution_2026) + oop_std,
      coverage_gap    = !mother_pub & !credit_ok,
      across(c(health_sticker, health_credits, health_standard, health_expired),
             \(x) if_else(state == "PR", NA_real_, x))
    )
}

# What a family pays toward marketplace premiums: nothing if no one buys a plan, the expected
# contribution (or the premium, if lower) with a tax credit, the full premium without one.
.paid <- function(market_premium, credit_ok, contribution) {
  case_when(market_premium == 0 ~ 0,
            credit_ok ~ pmin(market_premium, contribution),
            TRUE ~ market_premium)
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

# The same calculation for any family type. Expects columns state, pwages, childcare, depx,
# age1 and age2 (0 when there is no second child). Results are cached separately.
taxsim_family <- function(input_df, cache_path) {
  input <- input_df |>
    filter(!is.na(pwages), state != "PR") |>
    distinct(state, pwages, childcare, depx, age1, age2) |>
    arrange(state, pwages, childcare, depx, age1, age2) |>
    mutate(taxsimid = row_number(), year = 2022, mstat = "single", page = 30)
  if (file.exists(cache_path)) {
    cached <- readRDS(cache_path)
    if (identical(cached$input, input)) return(cached$output)
  }
  res <- usincometaxes::taxsim_calculate_taxes(input, return_all_information = TRUE)
  out <- input |>
    left_join(res, by = "taxsimid") |>
    transmute(state, pwages, childcare, depx, age1, age2,
              net_taxes = fiitax + siitax + fica / 2,
              child_care_credit = v24_child_care_credit)
  saveRDS(list(input = input, output = out), cache_path)
  out
}
