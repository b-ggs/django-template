from django.contrib.auth import get_user_model
from django.urls import reverse
from django.utils.crypto import get_random_string
from rest_framework.test import APITestCase


class AuthTests(APITestCase):
    def test_me_requires_authentication(self):
        response = self.client.get(reverse("me"))

        self.assertEqual(response.status_code, 401)

    def test_access_token_authenticates_user(self):
        password = get_random_string(20)
        get_user_model().objects.create_user(
            username="user",
            email="user@example.com",
            password=password,
        )

        response = self.client.post(
            reverse("token_obtain_pair"),
            {"username": "user", "password": password},
            format="json",
        )
        self.assertEqual(response.status_code, 200)

        self.client.credentials(
            HTTP_AUTHORIZATION=f"Bearer {response.json()['access']}"
        )
        response = self.client.get(reverse("me"))

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["email"], "user@example.com")
