"""Keep model training in tests independent of local inference artifacts."""
from tempfile import TemporaryDirectory

from django.test import override_settings
from django.test.runner import DiscoverRunner


class TransportTestRunner(DiscoverRunner):
    def run_tests(self, *args, **kwargs):
        with TemporaryDirectory(prefix="transport-models-") as directory:
            with override_settings(ML_ARTIFACTS_DIR=directory, FCM_ENABLED=False):
                return super().run_tests(*args, **kwargs)
