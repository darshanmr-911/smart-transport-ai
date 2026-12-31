"""Management command to idempotently import an annual event calendar workbook (.xlsx)."""

from __future__ import annotations

import json
from pathlib import Path

from django.core.management.base import BaseCommand, CommandError

from transport.annual_calendar import import_annual_calendar_workbook


class Command(BaseCommand):
    help = "Import Harohalli/Ramanagara 2025–2026 annual event calendar workbook idempotently."

    def add_arguments(self, parser):
        parser.add_argument("xlsx_path", type=str, help="Path to the .xlsx annual calendar workbook.")
        parser.add_argument("--actor", type=str, default="cli_admin", help="Audit actor username.")
        parser.add_argument("--target-year", type=int, default=2027, help="Planning target year.")

    def handle(self, *args, **options):
        path = Path(options["xlsx_path"]).expanduser()
        if not path.is_file():
            raise CommandError(f"Workbook not found: {path}")
        result = import_annual_calendar_workbook(
            path,
            file_name=path.name,
            actor_username=options["actor"],
            target_year=options["target_year"],
        )
        self.stdout.write(json.dumps(result, indent=2, default=str))
