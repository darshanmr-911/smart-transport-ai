# Depot-level monthly forecast

This backtest compares simple baselines, Ridge and XGBoost on the official monthly totals for each depot. So far no learned model has shown a dependable gain over repeating recent months.

## Why depot level

Each workbook has one real route sheet: October 2026 for Ramanagara and August 2026 for Harohalli. Every other route-level month is synthetic and was generated from that sheet, so route-level scores cannot measure forecasting skill. The official monthly totals in the `Summary` sheets are real for all 19 and 17 months, and are the only data used here.

The official totals are slightly higher than the route rows in the two real months: by 11,109 for Ramanagara and 2,350 for Harohalli.

## Run it

```sh
backend/.venv/bin/python backend/manage.py evaluate_depot_forecast
backend/.venv/bin/python backend/manage.py evaluate_depot_forecast --target shakthi --horizon 3
backend/.venv/bin/python backend/manage.py test transport.test_depot_forecast
```

No database is needed. `--target` accepts `total`, `shakthi` (women) or `non_shakthi` (men).

## Method

1. Forecast each month using only the months before it, starting after six months of history.
2. Choose the model on the validation months, October 2025 to April 2026.
3. Score it on the test months: May to August 2026 for Harohalli and May to October 2026 for Ramanagara.
4. Size an 80% interval from the validation errors, then check how many test months it covers.

Tests change later months on purpose and confirm that earlier forecasts, the chosen model and the interval width stay the same.

## Results, total passengers, one month ahead

MAPE is the average percentage error. There are 14 validation and 10 test forecasts per model.

| Model | Validation MAPE | Test MAPE | Test MAE |
| --- | ---: | ---: | ---: |
| 3-month mean, selected | 3.58% | 3.11% | 37,154 |
| 3-month daily rate | 3.80% | 2.74% | 37,079 |
| Exponential smoothing | 4.08% | 3.31% | 35,628 |
| Last month | 4.72% | 2.71% | 30,915 |
| Ridge | 5.28% | 2.30% | 28,291 |
| XGBoost | 6.53% | 3.81% | 44,906 |

- The ranking is not stable. Ridge is best on the test months but second worst on validation, and the selected 3-month mean loses to last month's value on the test months.
- XGBoost is worst on both. It has too few months to learn from.
- The 80% interval is ±4.8% and covered 6 of 10 test months, so treat it as too narrow.
- Ten test forecasts cannot separate models that differ by about one percentage point.

## Limits

- Each calendar month appears at most twice, so yearly seasonality and festival effects cannot be learned yet.
- These are monthly depot totals. They say nothing about individual routes, days or time slots.
- The forecast is not connected to the API, the app or the bus optimizer.

## When daily route data arrives

Keep the baselines and the split, and add weekday, holiday and event features. A learned model should replace a baseline only if it wins on both validation and test months.
