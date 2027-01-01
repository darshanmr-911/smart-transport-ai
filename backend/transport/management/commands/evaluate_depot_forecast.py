"""Management command to compare depot-level forecasts with naive baselines on official monthly totals."""

from django.conf import settings
from django.core.management.base import BaseCommand, CommandError

from machine_learning.depot_forecast import TARGET_COLUMNS, evaluate_depot_forecasts, load_official_totals


class Command(BaseCommand):
    help = "Backtest depot-level monthly forecasts against naive baselines. Reads data/ and needs no database."

    def add_arguments(self, parser):
        parser.add_argument("--target", choices=sorted(TARGET_COLUMNS), default="total")
        parser.add_argument("--horizon", type=int, default=1, help="Months ahead to forecast (default 1).")
        parser.add_argument("--test-months", type=int, default=4, help="Test months for the shorter depot (default 4).")

    def handle(self, *args, **options):
        try:
            panel = load_official_totals(settings.DATA_DIR, options["target"])
            result = evaluate_depot_forecasts(panel, options["horizon"], options["test_months"])
        except (ValueError, FileNotFoundError) as exc:
            raise CommandError(str(exc)) from exc

        validation, test = result["validation"], result["test"]
        self.stdout.write(
            f"Target={options['target']} | {result['horizon']} month(s) ahead | "
            f"{validation['n'].iloc[0]} validation and {test['n'].iloc[0]} test forecasts per model"
        )
        self.stdout.write(
            f"     {'Model':24s}{'Val MAPE':>10s}{'Test MAPE':>11s}{'Test MAE':>11s}{'vs last month':>15s}"
        )
        for name in validation.index:
            flag = "*" if name == result["selected_model"] else " "
            self.stdout.write(
                f" [{flag}] {name:24s}{validation.loc[name, 'mape']:9.2f}%{test.loc[name, 'mape']:10.2f}%"
                f"{test.loc[name, 'mae']:11,.0f}{test.loc[name, 'skill_vs_last_month']:+15.0%}"
            )
        self.stdout.write(
            f"Selected on validation: {result['selected_model']}. {result['interval_level']:.0%} interval: "
            f"+/-{result['interval_half_width_pct']:.1f}%, covering {result['interval_test_coverage']:.0%} of test months."
        )
        for row in result["forecasts"]:
            self.stdout.write(
                self.style.SUCCESS(
                    f"{row['depot']} {row['month']}: {row['forecast']:,} ({row['low']:,} to {row['high']:,})"
                )
            )
