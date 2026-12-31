"""Run the Flutter HTTP client against disposable Django data on loopback."""
import os
import subprocess
import tempfile
from pathlib import Path
from threading import Thread
from wsgiref.simple_server import make_server

os.environ.update(DJANGO_SETTINGS_MODULE="smart_transport.settings", DB_ENGINE="sqlite",
                  DEMO_DEFAULT_PASSWORD="local-integration-only", FCM_ENABLED="false",
                  DJANGO_ALLOWED_HOSTS="127.0.0.1")
import django
from django.conf import settings
from django.core.management import call_command
from django.core.wsgi import get_wsgi_application


def main():
    with tempfile.TemporaryDirectory(prefix="fleet-http-") as folder:
        settings.DATABASES["default"]["NAME"] = Path(folder) / "demo.sqlite3"
        settings.ML_ARTIFACTS_DIR = Path(folder)
        django.setup()
        from transport import daily_registry
        daily_registry.ROOT = Path(folder) / "daily"
        call_command("migrate", interactive=False, verbosity=0)
        call_command("load_depot_data")
        call_command("seed_transport_network")
        with make_server("127.0.0.1", 0, get_wsgi_application()) as server:
            thread = Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                subprocess.run([
                    "flutter", "test", "--no-pub", "-r", "expanded",
                    f"--dart-define=STA_TEST_PORT={server.server_port}",
                    "test/django_http.dart",
                ], cwd=settings.PROJECT_ROOT / "frontend", check=True)
            finally:
                server.shutdown()
                thread.join()


if __name__ == "__main__":
    main()
