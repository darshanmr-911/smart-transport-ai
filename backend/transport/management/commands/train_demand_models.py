"""Management command to train and benchmark Smart Transport AI demand models."""

from django.core.management.base import BaseCommand

from machine_learning.demand_pipeline import train_and_evaluate_demand_models


class Command(BaseCommand):
    help = "Train and evaluate Ridge, Random Forest, and XGBoost demand models with chronological splitting."

    def handle(self, *args, **options):
        summary = train_and_evaluate_demand_models()
        best = summary["selected_best_model"]
        self.stdout.write(
            self.style.SUCCESS(
                f"Run {summary['run_id']} ({summary['train_period']} -> {summary['test_period']}): "
                f"Best={best['model_name']} | MAE={best['mae']} | RMSE={best['rmse']} | R2={best['r2_score']}"
            )
        )
        for m in summary["compared_models"]:
            flag = "*" if m["is_selected_best"] else " "
            self.stdout.write(
                f" [{flag}] {m['model_name']:30s} MAE={m['mae']:8.2f}  RMSE={m['rmse']:8.2f}  R2={m['r2_score']:.4f}"
            )
