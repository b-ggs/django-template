from django.test import TestCase


class IndexViewTests(TestCase):
    def test_renders_home_page(self):
        response = self.client.get("/")

        self.assertContains(response, "Welcome to your new site!")

    def test_renders_translated_home_page(self):
        response = self.client.get("/", headers={"Accept-Language": "tl"})

        self.assertContains(response, "Maligayang pagdating sa iyong bagong site!")
