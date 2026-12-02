# 04_build_budget.R
# Basic-needs budget for single mothers, by county, 2022, and how it compares with the county's
# median single-mother income. Two versions: a mother with one infant, and a blended budget
# across the three family types the Census counts (columns ending in _blended). Run after
# 03_build_index.R.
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

weeks_per_year <- 52   # NDCP childcare prices are weekly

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

# ---- Blended budget across family types -------------------------------------------------------
# The budget above is for a mother with one infant. Most single mothers have older children, so
# the blended budget prices the three family types the Census counts (see FAMILY_TYPES in
# utils_budget.R) and averages them, weighting each county by its own mix of family types.

# Childcare by age. A child under 6 is spread evenly over ages 0-5: infant prices for ages 0-1,
# toddler for 2, preschool for 3-5. A child 6-17 gets school-age care at ages 6-12 (7 of 12
# years) and none at 13-17. Where a county has no school-age price, it is estimated from its
# preschool price and the state's (or, failing that, the national) median ratio of the two.
sa <- index |>
  transmute(GEOID, state, ratio = price_center_school_age / price_center_preschool)
sa_ratio_us    <- median(sa$ratio, na.rm = TRUE)
sa_ratio_state <- sa |> group_by(state) |>
  summarise(sa_ratio_state = if (all(is.na(ratio))) NA_real_ else median(ratio, na.rm = TRUE))

blend_base <- budget |>
  left_join(select(index, GEOID, price_center_school_age, price_center_preschool,
                   annual_center_toddler, annual_center_preschool,
                   single_mom_kids_under_6_onlyE, single_mom_kids_under_6_and_6_17E,
                   single_mom_kids_6_17_onlyE),
            by = "GEOID") |>
  left_join(sa_ratio_state, by = "state") |>
  mutate(
    school_age_imputed       = is.na(price_center_school_age) & !is.na(price_center_preschool),
    annual_center_school_age = coalesce(price_center_school_age,
                                        price_center_preschool * coalesce(sa_ratio_state, sa_ratio_us)) *
                               weeks_per_year,
    childcare_under_6 = (2 * annual_center_infant + annual_center_toddler + 3 * annual_center_preschool) / 6,
    childcare_6_17    = 7 / 12 * annual_center_school_age
  )
message(sum(blend_base$school_age_imputed), " counties have an estimated school-age childcare price")

# One row per county, family type and eligibility case
families <- blend_base |>
  select(GEOID, state, income, annual_rent_fmr2, rpp_goods, transport_annual,
         childcare_under_6, childcare_6_17, parent_limit_pct_fpl, infant_limit_pct_fpl,
         child_1_5_limit_pct_fpl, child_6_18_limit_pct_fpl, benchmark_40yo_monthly) |>
  cross_join(FAMILY_TYPES) |>
  health_family(oop) |>
  group_by(GEOID, family_type) |>
  summarise(
    across(c(state, income, annual_rent_fmr2, rpp_goods, transport_annual, childcare_under_6,
             childcare_6_17, kids_under_6, kids_6_17, tax_age1, tax_age2, coverage_gap), first),
    across(c(health_sticker, health_credits, health_standard, health_expired),
           \(x) sum(x * case_weight)),
    .groups = "drop"
  ) |>
  mutate(
    childcare = kids_under_6 * childcare_under_6 + kids_6_17 * childcare_6_17,
    food      = food_family(food, kids_under_6, kids_6_17) * rpp_goods,
    other     = other_share * (food + annual_rent_fmr2),
    budget    = annual_rent_fmr2 + childcare + food + transport_annual + other + health_standard,
    budget_expired = budget - health_standard + health_expired
  )

# Taxes and credits for each family type at the median income
fam_tax_input <- families |>
  transmute(state, pwages = round(income), childcare = round(coalesce(childcare, 0)),
            depx = kids_under_6 + kids_6_17, age1 = tax_age1, age2 = tax_age2)
fam_taxes <- taxsim_family(fam_tax_input, file.path(proc_dir, "taxsim_family_2022.rds"))

families <- families |>
  mutate(pwages = round(income), childcare_tax = round(coalesce(childcare, 0)),
         depx = kids_under_6 + kids_6_17, age1 = tax_age1, age2 = tax_age2) |>
  left_join(fam_taxes, by = c("state", "pwages", "childcare_tax" = "childcare", "depx", "age1", "age2")) |>
  mutate(
    income_after_tax = income - net_taxes,
    budget_share     = budget / income_after_tax,
    short            = income_after_tax < budget
  )

# Weights: each county's mix of single-mother families by children's ages (ACS B11003). A county
# with no single-mother families counted uses its state's mix.
mix <- blend_base |>
  transmute(GEOID, state,
            under_6_only     = single_mom_kids_under_6_onlyE,
            under_6_and_6_17 = single_mom_kids_under_6_and_6_17E,
            `6_17_only`      = single_mom_kids_6_17_onlyE) |>
  tidyr::pivot_longer(c(under_6_only, under_6_and_6_17, `6_17_only`),
                      names_to = "family_type", values_to = "families_n") |>
  group_by(state, family_type) |> mutate(state_n = sum(families_n, na.rm = TRUE)) |>
  group_by(GEOID) |>
  mutate(weight = if (sum(families_n, na.rm = TRUE) > 0) families_n / sum(families_n, na.rm = TRUE)
                  else state_n / sum(state_n)) |>
  ungroup() |>
  select(GEOID, family_type, weight)

families <- left_join(families, mix, by = c("GEOID", "family_type"))

blended <- families |>
  group_by(GEOID) |>
  summarise(
    budget_blended           = sum(weight * budget),
    budget_blended_expired   = sum(weight * budget_expired),
    income_after_tax_blended = sum(weight * income_after_tax),
    budget_share_blended     = sum(weight * budget_share),
    share_families_short_blended = sum(weight * short),   # share of the county's single-mother families
    childcare_blended        = sum(weight * childcare),
    health_blended_sticker   = sum(weight * health_sticker),
    health_blended_credits   = sum(weight * health_credits),
    health_blended_standard  = sum(weight * health_standard),
    health_blended_expired   = sum(weight * health_expired),
    .groups = "drop"
  ) |>
  mutate(health_share_blended = health_blended_standard / income_after_tax_blended)

# Each family type's budget and share, side by side, for the county file
by_type <- families |>
  select(GEOID, family_type, weight, budget, income_after_tax, budget_share) |>
  tidyr::pivot_wider(names_from = family_type, values_from = c(weight, budget, income_after_tax, budget_share))

budget <- budget |>
  left_join(blended, by = "GEOID") |>
  left_join(by_type, by = "GEOID") |>
  left_join(select(blend_base, GEOID, childcare_under_6, childcare_6_17, school_age_imputed), by = "GEOID")

# ---- Wage needed to cover the budget ----------------------------------------------------------
# The hourly wage, at full-time, full-year work (2,080 hours), at which a single mother's
# earnings after taxes and credits cover each family type's budget. Health care is recalculated
# at those earnings, since Medicaid and tax credits fall away as income rises. Because of those
# cliffs, more income can leave a family worse off for a stretch, so the wage needed is the
# lowest wage from which every higher wage also covers the budget.
#
# Taxes and health care depend on the state and family type, not the county, so they are
# calculated once on a grid of earnings ($1,000 steps up to $200,000) and interpolated between
# steps. Child care expenses for the tax credit are entered at the 2022 limits ($3,000 for one
# child, $6,000 for two), which nearly every county's childcare costs exceed.
earn_grid  <- seq(1000, 200000, by = 1000)
hours_year <- 2080
type_tax <- FAMILY_TYPES |>
  distinct(family_type, kids_under_6, kids_6_17, tax_age1, tax_age2) |>
  mutate(depx = kids_under_6 + kids_6_17, age1 = tax_age1, age2 = tax_age2,
         childcare = if_else(depx > 1, 6000, 3000))
wage_states <- setdiff(sort(unique(budget$state)), "PR")

tax_grid <- tidyr::expand_grid(state = wage_states, select(type_tax, depx, age1, age2, childcare),
                               pwages = earn_grid) |>
  taxsim_family(file.path(proc_dir, "taxsim_wage_grid_2022.rds")) |>
  left_join(select(type_tax, family_type, depx, age1, age2), by = c("depx", "age1", "age2")) |>
  select(state, family_type, earnings = pwages, net_taxes)

health_grid <- medicaid |>
  filter(state %in% wage_states) |>
  left_join(benchmark, by = "state") |>
  tidyr::expand_grid(income = earn_grid) |>
  cross_join(FAMILY_TYPES) |>
  health_family(oop) |>
  group_by(state, family_type, earnings = income) |>
  summarise(health = sum(health_standard * case_weight), .groups = "drop")

# For each county and family type: what earnings leave after taxes and health care, minus the
# rest of the budget
wage_needed <- families |>
  transmute(GEOID, state, family_type, weight,
            other_costs = annual_rent_fmr2 + childcare + food + transport_annual + other) |>
  filter(!is.na(other_costs)) |>
  inner_join(tax_grid, by = c("state", "family_type"), relationship = "many-to-many") |>
  inner_join(health_grid, by = c("state", "family_type", "earnings")) |>
  mutate(surplus = earnings - net_taxes - health - other_costs) |>
  arrange(GEOID, family_type, earnings) |>
  group_by(GEOID, family_type, weight) |>
  mutate(covered_from_here = rev(cumall(rev(surplus >= 0)))) |>
  summarise(
    i_first = suppressWarnings(min(which(covered_from_here))),
    earnings_needed = if (is.finite(i_first)) {
      if (i_first == 1) earnings[1] else {
        # straight line between the last step that falls short and the first that covers
        e0 <- earnings[i_first - 1]; s0 <- surplus[i_first - 1]; s1 <- surplus[i_first]
        e0 + (0 - s0) / (s1 - s0) * (earnings[i_first] - e0)
      }
    } else NA_real_,
    .groups = "drop"
  ) |>
  mutate(wage_needed = earnings_needed / hours_year) |>
  select(-i_first)
message(sum(is.na(wage_needed$wage_needed)), " county-family types need more than $200,000 a year")

wage_blended <- wage_needed |>
  group_by(GEOID) |>
  summarise(wage_needed_blended = sum(weight * wage_needed), .groups = "drop")

budget <- budget |>
  left_join(wage_blended, by = "GEOID") |>
  left_join(tidyr::pivot_wider(select(wage_needed, GEOID, family_type, wage_needed),
                               names_from = family_type, values_from = wage_needed,
                               names_prefix = "wage_needed_"), by = "GEOID") |>
  left_join(select(index, GEOID, effective_minwage), by = "GEOID") |>
  mutate(wage_needed_to_minwage = wage_needed_blended / effective_minwage)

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

cat("\nBlended budget across family types (median across counties):\n")
reliable |>
  summarise(across(c(budget_blended, income_after_tax_blended, budget_share_blended,
                     share_families_short_blended, childcare_blended, health_blended_standard,
                     health_share_blended, wage_needed_blended, wage_needed_to_minwage),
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
    across(c(budget_blended, budget_blended_expired, income_after_tax_blended, budget_share_blended,
             childcare_blended, health_blended_sticker, health_blended_credits, health_blended_standard,
             health_blended_expired, health_share_blended, wage_needed_blended,
             wage_needed_under_6_only, wage_needed_under_6_and_6_17, wage_needed_6_17_only,
             wage_needed_to_minwage),
           \(x) weighted.mean(x, single_mom_kids_under_18E, na.rm = TRUE)),
    share_families_short_blended = weighted.mean(share_families_short_blended, single_mom_kids_under_18E,
                                                 na.rm = TRUE),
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
