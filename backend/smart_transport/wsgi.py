"""WSGI config for Smart Transport AI."""

import os

from django.core.wsgi import get_wsgi_application

os.environ.setdefault("DJANGO_SETTINGS_MODULE", "smart_transport.settings")

application = get_wsgi_application()
