"""REST API endpoints for Excel/CSV dataset uploads, import logs, and data provenance auditing."""

from __future__ import annotations

from rest_framework import status
from rest_framework.parsers import FormParser, JSONParser, MultiPartParser
from rest_framework.response import Response
from rest_framework.views import APIView

from .dataset_importer import import_transport_dataset, inspect_builtin_workbooks_provenance
from .models import DatasetImportLog
from .permissions import IsAuthenticatedRole, IsSuperAdmin


class DatasetProvenanceView(APIView):
    """Returns transparent breakdown of Actual vs Synthetic vs Simulation data and Excel Summary reconciliation."""

    permission_classes = [IsAuthenticatedRole]

    def get(self, request):
        return Response(inspect_builtin_workbooks_provenance())


class DatasetImportListUploadView(APIView):
    """Upload an Excel (.xlsx) or CSV (.csv) dataset or list past dataset import audit logs."""

    permission_classes = [IsSuperAdmin]
    parser_classes = [MultiPartParser, FormParser, JSONParser]

    def get(self, request):
        logs = DatasetImportLog.objects.select_related("imported_by").all()[:30]
        return Response(
            {
                "count": len(logs),
                "imports": [
                    {
                        "id": lg.id,
                        "file_name": lg.file_name,
                        "file_format": lg.file_format,
                        "depot_label": lg.depot_label,
                        "sheet_name": lg.sheet_name,
                        "total_rows_read": lg.total_rows_read,
                        "rows_imported": lg.rows_imported,
                        "actual_rows_count": lg.actual_rows_count,
                        "synthetic_rows_count": lg.synthetic_rows_count,
                        "duplicate_rows_skipped": lg.duplicate_rows_skipped,
                        "invalid_rows_rejected": lg.invalid_rows_rejected,
                        "missing_values_cleaned": lg.missing_values_cleaned,
                        "columns_mapped": lg.columns_mapped_json,
                        "validation_warnings": lg.validation_warnings_json[:15],
                        "status": lg.status,
                        "imported_by": lg.imported_by.username if lg.imported_by else "system",
                        "imported_at": lg.imported_at.isoformat(),
                    }
                    for lg in logs
                ],
            }
        )

    def post(self, request):
        uploaded = request.FILES.get("file")
        csv_text = request.data.get("csv_content")

        if uploaded is None and not csv_text:
            return Response(
                {"detail": "Provide either a multipart 'file' (.xlsx/.csv) or 'csv_content'."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        default_depot = (request.data.get("depot") or "").strip() or None
        sheet_name = (request.data.get("sheet_name") or "").strip() or None
        dry_run = str(request.data.get("dry_run", "false")).lower() in ("1", "true", "yes")
        skip_dups = True
        if uploaded and (uploaded.size > 16000000 or not uploaded.name.lower().endswith((".xlsx", ".csv"))):
            return Response({"detail": "Choose CSV or XLSX up to 16 MB"}, status=400)

        try:
            if uploaded is not None:
                result = import_transport_dataset(
                    uploaded,
                    file_name=uploaded.name,
                    default_depot=default_depot,
                    sheet_name=sheet_name,
                    skip_existing_duplicates=skip_dups,
                    dry_run=dry_run,
                    imported_by=request.user,
                )
            else:
                file_name = (request.data.get("file_name") or "inline_upload.csv").strip()
                if not file_name.lower().endswith(".csv"):
                    file_name += ".csv"
                result = import_transport_dataset(
                    str(csv_text).encode("utf-8"),
                    file_name=file_name,
                    default_depot=default_depot,
                    skip_existing_duplicates=skip_dups,
                    dry_run=dry_run,
                    imported_by=request.user,
                )
        except ValueError as exc:
            return Response({"detail": str(exc)}, status=status.HTTP_400_BAD_REQUEST)

        return Response(result, status=status.HTTP_201_CREATED if not dry_run else status.HTTP_200_OK)
