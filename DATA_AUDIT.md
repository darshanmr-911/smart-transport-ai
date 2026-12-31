# Pre-training audit of the December uploads

Both monthly uploads match the two repository workbooks byte for byte.
Use Master_Data only. Summary, monthly tabs and notes provide context and
repeat observations. The key is depot, year, month number and schedule.
All 2,607 incoming keys already exist. Neither workbook adds monthly history.

| Depot | Inclusive months | Schedules | Route labels | Rows | Passenger total |
|---|---|---:|---:|---:|---:|
| Ramanagara | Apr 2025–Oct 2026 | 88 | 50 | 1,672 | 25,496,887 |
| Harohalli | Apr 2025–Aug 2026 | 55 | 22 | 935 | 11,491,696 |

No missing master cells, duplicate keys or component mismatches. The files
label 143 rows Actual (unverified) and 2,464 Synthetic. Monthly festival
strings have no precise dates. They cannot identify daily changes.

## Synthetic daily pack

The README and data audit describe calibration and gaps. Treat the whole
pack as simulation, including dates beyond the import day. Row 5 contains
headers for tabs 1–8. Daily numeric counts reconcile to free plus paid
on all 52,195 rows. No missing cells or repeated date/depot/schedule keys.
Jan 1 through Dec 31 2026 covers 365 days per schedule.

| Depot | Schedules | From/to pairs | Rows | Shakthi | Total |
|---|---:|---:|---:|---:|---:|
| HRH | 55 | 22 | 20,075 | 5,683,445 | 8,881,002 |
| RMN | 88 | 49 | 32,120 | 14,371,624 | 21,517,965 |

EXP and ORD occur in both depots. RMN also has CITY and ASHWAMEDHA.
Schedules have at least one scheduled and operated trip. Endpoint pairs
can combine distinct services. Retain schedule IDs as strings. Keep this
series separate from overlapping monthly totals, including Jan–Aug for HRH
and Jan–Oct for RMN. Never sum the two grains.

Event master has 48 complete intervals (29 distinct labels) from Jan 13
2025 through Dec 31 2026. Dates are ordered. Some intervals overlap.
Only 2026 has daily coverage. Compare each affected depot with nearby
non-event days of the same weekday and schedule. Changes describe
associations in synthetic data. Attendance is estimated. No confirmed
2027 schedule or independent evidence of annual effects is available.

Special ops has 74 rows linked by event ID (192 blanks). Extra-trip
passengers may already be counted. Schedule master has 143 rows (88 blanks),
fleet master 150 vehicles and daily fleet 1,158 depot days. Distance has
28 links. Context has 579 dates (946 blanks). Fleet and context span
Apr 2025–Oct 2026, leaving Nov–Dec without daily context. Exclude these
tables from passenger sums and avoid using observed operations, revenue,
load or weather as advance prediction features. Verify fleet and crew
availability separately before any transfer.
