# Reference tables for the basic-needs budget

These small tables are entered by hand from published sources and read by `R/04_build_budget.R`. Each row was checked against the source linked below in December 2026.

## medicaid_chip_2022.csv

| Column | Meaning | Source |
|---|---|---|
| `expansion_2022` | 1 if the state had adopted the ACA Medicaid expansion in 2022 (38 states and DC; Missouri and Oklahoma began in 2021). North Carolina and South Dakota expanded in 2023 and are 0 here. | [KFF, Status of State Medicaid Expansion Decisions](https://www.kff.org/medicaid/status-of-state-medicaid-expansion-decisions/) |
| `parent_limit_pct_fpl` | Highest income at which a parent qualifies for Medicaid, as a percent of the federal poverty line, January 2022. 138 in expansion states (160 in Connecticut, 221 in DC); the state's limit for parents elsewhere. | [KFF, Medicaid Income Eligibility Limits for Parents, 2002-2026](https://www.kff.org/medicaid/state-indicator/medicaid-income-eligibility-limits-for-parents/) |
| `infant_limit_pct_fpl` | Highest Medicaid or CHIP limit for infants under 1, July 2022, plus the 5-point income disregard. | [MACPAC, Exhibit 35, December 2022](https://www.macpac.gov/wp-content/uploads/2022/12/EXHIBIT-35.-Medicaid-and-CHIP-Income-Eligibility-Levels-Children-and-Pregnant-Women.pdf) |
| `child_1_5_limit_pct_fpl`, `child_6_18_limit_pct_fpl` | The same for children aged 1–5 and 6–18 (highest of the Medicaid, Medicaid-expansion CHIP and separate CHIP limits), July 2022, plus the 5-point disregard. Used by the blended budget. | MACPAC, Exhibit 35 (above) |
| `pregnant_limit_pct_fpl` | Medicaid limit for pregnant women, July 2022, plus the 5-point disregard. CHIP coverage of pregnancy is left out because it does not extend into the postpartum year. | MACPAC, Exhibit 35 (above) |
| `postpartum_12m_2022` | 1 if the state's 12-month postpartum Medicaid extension was approved or implemented during 2022 (27 states including DC), 0 if it came later. Based on the CMS approval dates in KFF's tracker (data as of July 15, 2026); Tennessee extended coverage under its existing waiver from April 1, 2022, and Florida, New Jersey and Virginia through section 1115 waivers approved by August 2022. Arkansas has not adopted the extension. Approval dates can fall after the date coverage began, since many states' extensions took effect from April 2022. | [KFF, Medicaid Postpartum Coverage Extension Tracker](https://www.kff.org/medicaid/report/medicaid-postpartum-coverage-extension-tracker/); [KFF, August 2022 update](https://www.kff.org/policy-watch/as-2022-legislative-sessions-end-most-states-are-adopting-new-option-to-extend-medicaid-postpartum-coverage/) |

Puerto Rico is not included: its Medicaid program uses its own poverty level and it has no ACA marketplace.

## marketplace_benchmark_2022.csv

`benchmark_40yo_monthly`: the average monthly premium of the second-lowest-cost silver (benchmark) plan for a 40-year-old in 2022, weighted by plan selections. Source: [KFF, Marketplace Average Benchmark Premiums](https://www.kff.org/affordable-care-act/state-indicator/marketplace-average-benchmark-premiums/). The budget scales it to a 30-year-old mother and an infant with the federal default age curve.

## irs_transport_2022.csv

IRS Collection Financial Standards for transportation, in effect for cases filed from May 15 to October 31, 2022: monthly operating costs for one car by Census region and for the metro areas the IRS lists (matched to OMB's 2023 metro area codes in `cbsa_codes`; the IRS's Los Angeles area includes the Riverside-San Bernardino metro). The national ownership cost for one car is $588 a month. Source: U.S. Trustee Program, IRS Local Transportation Expense Standards ([Northeast](https://www.justice.gov/ust/eo/bapcpa/20220515/bci_data/IRS_Trans_Exp_Stds_NE.htm), [Midwest](https://www.justice.gov/ust/eo/bapcpa/20220515/bci_data/IRS_Trans_Exp_Stds_MW.htm), [South](https://www.justice.gov/ust/eo/bapcpa/20220515/bci_data/IRS_Trans_Exp_Stds_SO.htm), [West](https://www.justice.gov/ust/eo/bapcpa/20220515/bci_data/IRS_Trans_Exp_Stds_WE.htm)).

## ce_other_necessities_2022.csv

Average annual spending of households in the second-lowest income fifth, 2022, from the [BLS Consumer Expenditure Survey](https://www.bls.gov/cex/tables/calendar-year/mean-item-share-average-standard-error/cu-income-quintiles-before-taxes-2022.pdf). Other necessities (apparel, personal care, household furnishings, operations and supplies, telephone, reading) are divided by food, shelter and utilities other than telephone, giving 32.9%. The budget applies that share to its food and rent. This follows the Economic Policy Institute's method; EPI's 2023 figure is 33.6%.
