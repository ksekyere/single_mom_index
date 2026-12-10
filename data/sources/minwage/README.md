# Reference table for local and regional minimum wages

`local_minwage_2022.csv` is entered by hand from the sources linked in its `source` column and read by `R/02_clean.R` (through `R/utils_minwage.R`). Each rate was checked against its source in December 2026. Rates are those in effect on **July 1, 2022**, the date that matches the 2022 state rates the index takes from the Department of Labor through FRED.

## Columns

| Column | Meaning |
|---|---|
| `state` | State abbreviation |
| `scope` | What the rate covers: `state` (replaces the state rate), `region` (a regional state rate that replaces the state rate for a whole county), `county` (a county ordinance covering the whole county), `county_balance` (a county ordinance counted for the county's unincorporated area only), or `place` (a city ordinance) |
| `area` | For places, the Census name of the place (for example "Seattle city"), used to find its population; for counties, the county name |
| `geoid` | County FIPS code for `region`, `county` and `county_balance` rows; state code for the `state` row |
| `rate` | Hourly minimum wage in effect on July 1, 2022 |
| `effective_date` | When that rate took effect |
| `applies_to` | Which employers the rate covers, and the other rates where an ordinance sets several |
| `source`, `note` | Where the rate comes from, and anything that changes how it reads |

## Choices

- **One rate per place: the rate for larger employers.** Where an ordinance sets lower rates for small employers (Chicago, Montgomery County, Howard County, Minneapolis, St. Paul, Hayward, Novato, Sonoma, West Hollywood, Rockland, Seattle), the table uses the rate for larger employers, as the state rates do (Minnesota, Maryland). St. Paul is the exception to the largest tier: its $15.00 rate applied only to employers with more than 10,000 workers, so the table uses $13.50, the rate for employers with 101 to 10,000.
- **California's state rate is $15.00, not FRED's $14.00.** In 2022 California's minimum wage was $15.00 for employers with 26 or more workers and $14.00 for smaller employers; FRED reports the smaller-employer rate. The `state` row replaces it ([California DIR, MW-2022](https://www.dir.ca.gov/IWC/MW-2022.pdf)).
- **Regional state rates.** New York's rate was $15.00 in New York City, Nassau, Suffolk and Westchester and $13.20 elsewhere (the FRED value). Oregon's was $14.75 in the Portland metro area, $13.50 in standard counties (the FRED value) and $12.50 in 18 nonurban counties. The Portland metro rate applies inside the urban growth boundary, which covers most but not all of Multnomah, Washington and Clackamas counties; the table applies it to the whole of each.
- **Cook County.** The county ordinance ($13.35) applies in unincorporated areas and in suburbs that did not opt out. Most suburbs opted out and the list changes, so the table counts the county rate for unincorporated Cook County only. This understates its reach.
- **Left out.** Ordinances that applied only to some industries (SeaTac's hospitality and transportation rate), ordinances that took effect after July 1, 2022 (among them Edgewater and Boulder County, Colorado; Tukwila, Bellingham, Burien, Everett, Renton and unincorporated King County, Washington; Prince George's County, Maryland; Lincoln and Omaha, Nebraska; unincorporated San Mateo County), ordinances overturned by state law (for example St. Louis and Kansas City, Missouri; Birmingham, Alabama), and New Mexico ordinances whose rates were at or below the state's $11.50 in 2022 (Albuquerque, Bernalillo County, Las Cruces).

## How the county minimum wage is calculated

Each county starts from its state's rate (or a regional rate). A county ordinance raises it for the whole county. A city ordinance, or a county ordinance for unincorporated areas, raises it for that part of the county. The county minimum wage is the average over the county's residents, using the Census Bureau's July 1, 2022 population estimates for each city's part of each county ([SUB-EST2022](https://www.census.gov/data/datasets/time-series/demo/popest/2020s-total-cities-and-towns.html), downloaded by `01_download.R`). For example, a county where a third of residents live in a city with a $16.00 minimum and the state rate is $13.00 gets $14.00.

Minimum wage laws apply where people work, not where they live, and many people work in a different city from the one they live in. The population average is an approximation of the rate a county's minimum-wage workers face.

Main sources: [UC Berkeley Labor Center, California city and county minimum wages as of July 1, 2022](https://laborcenter.berkeley.edu/california-city-and-county-minimum-wage-rates-archive/); [Economic Policy Institute, local increases on January 1, 2022](https://www.epi.org/chart/local-minimum-wage-increases-2022/) and [July 1, 2022](https://www.epi.org/chart/july-2022-mw-increases-table-2-16-cities-and-counties-increased-their-minimum-wage-july-1st-2022/); city, county and state labor agencies as linked in each row; and the [Labor Center's inventory of city and county ordinances](https://laborcenter.berkeley.edu/inventory-of-us-city-and-county-minimum-wage-ordinances) for which places had ordinances.
