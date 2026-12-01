import unittest
from unittest.mock import patch

from app import create_app


class GatewayTest(unittest.TestCase):
    def setUp(self):
        self.client = create_app().test_client()

    def test_health(self):
        response = self.client.get("/health")
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["status"], "ok")

    @patch("routes.auth_routes.auth_service.login", return_value=(True, "token", None))
    def test_login(self, login):
        response = self.client.post(
            "/auth/login",
            json={"email": "user@test.com", "password": "12345"},
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["token"], "token")
        login.assert_called_once_with("user@test.com", "12345")

    def test_login_invalido(self):
        response = self.client.post(
            "/auth/login", json={"email": "invalido", "password": "12345"}
        )
        self.assertEqual(response.status_code, 400)


if __name__ == "__main__":
    unittest.main()
