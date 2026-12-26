from django.core.files.storage import default_storage
from django.test import SimpleTestCase, TestCase


class HealthTests(TestCase):
    def test_returns_ok(self):
        response = self.client.get("/health/")

        self.assertEqual(response.status_code, 200)


class StorageTests(SimpleTestCase):
    def test_default_storage_is_configured(self):
        self.assertFalse(default_storage.exists("missing.txt"))
