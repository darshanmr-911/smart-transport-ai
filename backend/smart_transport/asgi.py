"""ASGI config for Smart Transport AI."""

import os

from django.core.asgi import get_asgi_application

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "smart_transport.settings")

application = get_asgi_application()
