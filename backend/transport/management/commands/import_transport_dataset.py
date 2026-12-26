"""Management command to import any Excel (.xlsx) or CSV (.csv) dataset via the reusable importer."""

from pathlib import Path

from django.core.management.base import BaseCommand, CommandError

from transport.dataset_importer import import_transport_dataset


class Command(BaseCommand):
    help = "Import passenger demand records from an Excel (.xlsx) or CSV (.csv) file."

    def add_arguments(self, parser):
        parser.add_argument("file_path", type=str, help="Path to the .xlsx or .csv file.")
        parser.add_argument("--depot", type=str, default=None, help="Default depot name if omitted in rows.")
        parser.add_argument("--sheet", type=str, default=None, help="Excel sheet name (defaults to Master_Data).")
        parser.add_argument("--dry-run", action="store_true", help="Validate without writing to the database.")

    def handle(self, *args, **options):
        path = Path(options["file_path"]).resolve()
        if not path.exists():
            raise CommandError(f"Dataset file not found: {path}")

        res = import_transport_dataset(
            path,
            default_depot=options["depot"],
            sheet_name=options["sheet"],
            dry_run=options["dry_run"],
        )
        self.stdout.write(
            self.style.SUCCESS(
                f"Dataset '{res['file_name']}' ({res['file_format']}): "
                f"read={res['total_rows_read']}, imported={res['rows_imported']}, "
                f"actual={res['actual_rows_count']}, synthetic={res['synthetic_rows_count']}, "
                f"duplicates_skipped={res['duplicate_rows_skipped']}, "
                f"invalid_rejected={res['invalid_rows_rejected']}, "
                f"missing_cleaned={res['missing_values_cleaned']}."
            )
        )
