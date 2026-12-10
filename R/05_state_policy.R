# 05_state_policy.R
# State policies that help or fail single mothers, 2022, beside the state index and budget.
# Reads the hand-entered table data/sources/policy/state_policy_2022.csv (sources in that
# folder's README) and the state outputs of 03_build_index.R and 04_build_budget.R.
# Needs no download or API key. Run after 04_build_budget.R.
#
# Measures (all for 2022)
#   pfml_2022                 1 if a state paid family and medical leave program paid benefits
#   paid_sick_2022            1 if a state law required paid sick days (or paid leave for any reason)
#   eitc_2022, eitc_pct_families, eitc_refundable   state earned income tax credit
#   ctc_2022                  state child tax credit: refundable, nonrefundable or none
#   childcare_limit_*         highest income at which a family of three can first get a
#                             childcare subsidy (CCDF), October 1, 2022
#   tanf_max_*                largest monthly TANF cash benefit for a family of three, July 2022
#   cs_passthrough_level, cs_kept_one_child   child support a family on TANF keeps each month
# Measures built here
#   childcare_limit_annual_3     the subsidy income limit for a year
#   childcare_limit_to_wage_needed   that limit divided by the yearly earnings at the wage
#                                needed to cover the blended budget (below 1: she loses
#                                eligibility before she earns enough to pay full price)
#   tanf_max_annual_3            the TANF maximum for a year
#   tanf_share_budget            that amount as a share of the state's blended budget

library(dplyr)
library(here)

out_dir <- here("output")

policy <- read.csv(here("data", "sources", "policy", "state_policy_2022.csv"),
                   colClasses = c(state = "character"))
index  <- read.csv(file.path(out_dir, "index_state_2022.csv"))
budget <- read.csv(file.path(out_dir, "budget_state_2022.csv"))

hours_per_year <- 2080

state_policy <- index |>
  select(state, state_name, single_mom_families) |>
  full_join(policy, by = "state") |>
  left_join(budget |> select(state, budget_blended, wage_needed_blended), by = "state") |>
  mutate(
    childcare_limit_annual_3 = childcare_limit_monthly_3 * 12,
    earnings_needed = wage_needed_blended * hours_per_year,
    childcare_limit_to_wage_needed = childcare_limit_annual_3 / earnings_needed,
    tanf_max_annual_3 = tanf_max_3 * 12,
    tanf_share_budget = tanf_max_annual_3 / budget_blended
  ) |>
  select(-budget_blended, -wage_needed_blended, -earnings_needed) |>
  arrange(state)

stopifnot(
  !anyDuplicated(state_policy$state),
  all(policy$state %in% state_policy$state)
)

write.csv(state_policy, file.path(out_dir, "state_policy_2022.csv"), row.names = FALSE)

# Counts for the README, weighted by single-mother families where it says so
families <- sum(state_policy$single_mom_families[state_policy$state != "PR"], na.rm = TRUE)
share_families <- \(x) sum(state_policy$single_mom_families[x %in% TRUE & state_policy$state != "PR"],
                           na.rm = TRUE) / families
message(sprintf(
  "Paid family leave: %d states (%.0f%% of single-mother families); paid sick days: %d (%.0f%%); state EITC: %d (%.0f%%); refundable CTC: %d (%.0f%%)",
  sum(state_policy$pfml_2022 == 1, na.rm = TRUE), 100 * share_families(state_policy$pfml_2022 == 1),
  sum(state_policy$paid_sick_2022 == 1, na.rm = TRUE), 100 * share_families(state_policy$paid_sick_2022 == 1),
  sum(state_policy$eitc_2022 == 1, na.rm = TRUE), 100 * share_families(state_policy$eitc_2022 == 1),
  sum(state_policy$ctc_2022 == "refundable", na.rm = TRUE), 100 * share_families(state_policy$ctc_2022 == "refundable")
))
message(sprintf(
  "No child support pass-through: %d states (%.0f%% of single-mother families); subsidy limit below the earnings needed: %d of %d states with both",
  sum(state_policy$cs_passthrough_level == "none", na.rm = TRUE),
  100 * share_families(state_policy$cs_passthrough_level == "none"),
  sum(state_policy$childcare_limit_to_wage_needed < 1, na.rm = TRUE),
  sum(!is.na(state_policy$childcare_limit_to_wage_needed))
))
