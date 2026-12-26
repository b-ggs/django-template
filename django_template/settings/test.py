from .base import *  # noqa

DJANGO_ENV = "test"

SECRET_KEY = "test"  # pragma: allowlist secret  # noqa: S105

# Render static URLs without needing Tailwind and collectstatic to have run
STORAGES = {
    **STORAGES,  # noqa: F405
    "staticfiles": {
        "BACKEND": "django.contrib.staticfiles.storage.StaticFilesStorage",
    },
}
