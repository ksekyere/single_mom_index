# 04_build_budget.R
# Basic-needs budget for a single mother with one infant, by county, 2022, and how it compares
# with the county's median single-mother income. Run after 03_build_index.R.
#
# Budget = rent + child care + food + transportation + health care + other necessities
#   rent             HUD 2-bedroom Fair Market Rent (from the index)
#   child care       full-time infant center care (from the index)
#   food             USDA Low-Cost Food Plan, adjusted by the local goods price level (BEA)
#   transportation   IRS 2022 standards: one car's ownership plus local operating costs
#   health care      six coverage scenarios (see utils_budget.R); "standard" is the default
#   other necessities  32.9% of food plus rent (BLS Consumer Expenditure Survey, 2022)
# Taxes and credits (TAXSIM) are subtracted from income rather than added to the budget, so the
# comparison is: income after taxes and credits vs. the cost of basic needs.

library(dplyr)
library(tidyr)
library(here)
library(sf)

source(here("R", "utils_budget.R"))

raw_dir  <- here("data", "raw")
src_dir  <- here("data", "sources", "budget")
proc_dir <- here("data", "processed")
out_dir  <- here("output")

index <- readRDS(file.path(proc_dir, "index_county_2022.rds")) |> st_drop_geometry() |> as_tibble()

# ---- Reference tables entered by hand (see data/sources/budget/README.md) ----------------
medicaid  <- read.csv(file.path(src_dir, "medicaid_chip_2022.csv"), colClasses = c(state = "character"))
benchmark <- read.csv(file.path(src_dir, "marketplace_benchmark_2022.csv"), colClasses = c(state = "character"))
irs       <- read.csv(file.path(src_dir, "irs_transport_2022.csv"), colClasses = "character") |>
  mutate(operating_one_car_monthly = as.numeric(operating_one_car_monthly))
ce        <- read.csv(file.path(src_dir, "ce_other_necessities_2022.csv"))
other_share <- sum(ce$amount[ce$group == "numerator"]) / sum(ce$amount[ce$group == "denominator"])

# ---- Downloaded sources ---------------------------------------------------------------
cbsa      <- read_cbsa_counties(file.path(raw_dir, "omb_list1_2023.xlsx"))
rpp_msa   <- read_rpp(file.path(raw_dir, "bea_marpp.zip"))
rpp_state <- read_rpp(file.path(raw_dir, "bea_sarpp.zip"))
food      <- food_cost(file.path(raw_dir, "usda_lowcost_food_plan.xlsx"))
oop       <- meps_oop(file.path(raw_dir, "meps_h243.dta"))

cat("\nFood (USDA Low-Cost Plan, June 2022, national, two-person household): $",
    round(food$annual_national), " a year\n", sep = "")
cat("Other necessities: ", round(100 * other_share, 1), "% of food plus rent\n", sep = "")
cat("Out-of-pocket health spending (MEPS 2022):\n"); print(round(oop))

# ---- Prices by county -------------------------------------------------------------------
prices <- county_prices(select(index, GEOID, state, state_code), cbsa, rpp_msa, rpp_state, irs)

# The 2023 delineation already uses Connecticut's planning regions. If a county finds no
# metro area and no state price, say so rather than fill it silently.
missing_prices <- prices |> filter(is.na(rpp_goods) | is.na(operating_one_car))
if (nrow(missing_prices) > 0) {
  message(nrow(missing_prices), " counties have no price level or transport cost:")
  print(count(missing_prices, state))
}

# ---- Budget --------------------------------------------------------------------------------
budget <- index |>
  select(GEOID, state, state_code, state_name, county_label, reliability,
         single_mom_kids_under_18E, income, income_moe,
         annual_rent_fmr2, annual_center_infant) |>
  left_join(select(prices, GEOID, metro, cbsa_code, rpp_goods, rpp_source, irs_area, operating_one_car),
            by = "GEOID") |>
  left_join(medicaid, by = "state") |>
  left_join(benchmark, by = "state") |>
  mutate(
    food_annual           = food$annual_national * rpp_goods,
    transport_annual      = (IRS_OWNERSHIP_ONE_CAR + operating_one_car) * 12,
    other_annual          = other_share * (food_annual + annual_rent_fmr2)
  ) |>
  health_scenarios(oop)

# Taxes and credits at the median income
taxes <- taxsim_2022(budget, file.path(proc_dir, "taxsim_2022.rds"))
budget <- budget |>
  mutate(pwages = round(income), childcare = round(coalesce(annual_center_infant, 0))) |>
  left_join(taxes, by = c("state", "pwages", "childcare")) |>
  select(-pwages, -childcare) |>
  mutate(
    income_after_tax = income - net_taxes,
    budget_without_health = annual_rent_fmr2 + annual_center_infant + food_annual +
                            transport_annual + other_annual,
    across(c(health_sticker, health_credits, health_standard, health_postpartum, health_continuous,
             health_expired),
           \(h) budget_without_health + h, .names = "budget_{str_remove(.col, 'health_')}"),
    budget_share     = budget_standard / income_after_tax,      # default: standard 2022 rules
    budget_shortfall = income_after_tax - budget_standard,       # negative = short of basic needs
    covers_basic_needs = budget_shortfall >= 0,
    public_coverage_saves = health_sticker - health_standard,
    expired_credits_cost  = health_expired - health_standard,   # extra cost once the larger credits ended

    # The same budget without child care, for mothers with free care or children past
    # childcare age. Without a child care bill there is no child care credit, so it is
    # taken back out of income after taxes and credits.
    # built from its parts, so states without 2022 childcare prices still get it
    budget_no_childcare            = annual_rent_fmr2 + food_annual + transport_annual +
                                     other_annual + health_standard,
    income_after_tax_no_childcare  = income_after_tax - coalesce(child_care_credit, 0),
    budget_share_no_childcare      = budget_no_childcare / income_after_tax_no_childcare,
    budget_shortfall_no_childcare  = income_after_tax_no_childcare - budget_no_childcare,
    covers_basic_needs_no_childcare = budget_shortfall_no_childcare >= 0
  )

# ---- Quick look -------------------------------------------------------------------------------
reliable <- budget |> filter(reliability != "low")

cat("\nBasic-needs budget, single mother with one infant (counties with medium or high reliability):\n")
reliable |>
  summarise(
    counties                     = sum(!is.na(budget_standard)),
    median_budget                = median(budget_standard, na.rm = TRUE),
    median_income_after_tax      = median(income_after_tax, na.rm = TRUE),
    median_budget_share          = median(budget_share, na.rm = TRUE),
    share_counties_short         = mean(!covers_basic_needs, na.rm = TRUE),
    median_budget_no_childcare   = median(budget_no_childcare, na.rm = TRUE),
    median_budget_share_no_childcare = median(budget_share_no_childcare, na.rm = TRUE),
    share_counties_short_no_childcare = mean(!covers_basic_needs_no_childcare, na.rm = TRUE),
    median_health_sticker        = median(health_sticker, na.rm = TRUE),
    median_health_standard       = median(health_standard, na.rm = TRUE),
    counties_in_coverage_gap     = sum(coverage_gap_standard, na.rm = TRUE)
  ) |>
  print(width = Inf)

cat("\nHealth care cost by scenario (median across counties):\n")
reliable |>
  summarise(across(c(health_sticker, health_credits, health_standard, health_postpartum, health_continuous,
                     health_expired, expired_credits_cost),
                   \(x) median(x, na.rm = TRUE))) |>
  print(width = Inf)

cat("\nTaxes and credits at the median income (median across counties):\n")
reliable |>
  summarise(across(c(income, federal_income_tax, state_income_tax, payroll_tax, eitc,
                     child_tax_credit, child_care_credit, net_taxes, income_after_tax),
                   \(x) median(x, na.rm = TRUE))) |>
  print(width = Inf)

cat("\nMother's coverage under standard 2022 rules:\n")
print(count(reliable, mother_coverage_standard))

# ---- State summary, weighting counties by single-mother families ------------------------------
state_budget <- reliable |>
  group_by(state, state_name) |>
  summarise(
    counties               = n(),
    single_mom_families    = sum(single_mom_kids_under_18E, na.rm = TRUE),
    expansion_2022         = first(expansion_2022),
    across(c(budget_standard, budget_sticker, budget_credits, budget_postpartum, budget_continuous, budget_expired,
             health_sticker, health_credits, health_standard, health_postpartum, health_continuous, health_expired,
             budget_no_childcare, income_after_tax, budget_share, budget_share_no_childcare),
           \(x) weighted.mean(x, single_mom_kids_under_18E, na.rm = TRUE)),
    share_families_short   = weighted.mean(!covers_basic_needs, single_mom_kids_under_18E, na.rm = TRUE),
    share_families_short_no_childcare = weighted.mean(!covers_basic_needs_no_childcare,
                                                      single_mom_kids_under_18E, na.rm = TRUE),
    counties_in_coverage_gap = sum(coverage_gap_standard, na.rm = TRUE),
    .groups = "drop"
  ) |>
  arrange(desc(budget_share))

# ---- Save --------------------------------------------------------------------------------------
saveRDS(budget, file.path(proc_dir, "budget_county_2022.rds"))
write.csv(budget,       file.path(out_dir, "budget_county_2022.csv"), row.names = FALSE)
write.csv(state_budget, file.path(out_dir, "budget_state_2022.csv"),  row.names = FALSE)
message("Saved budget outputs to ", out_dir)
