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
        self.assertEqual(response.json["code"], "VALIDATION_ERROR")

    @patch(
        "routes.auth_routes.auth_service.login",
        return_value=(False, None, {"message": "Não autorizado", "status": 401}),
    )
    def test_login_recusado(self, _):
        response = self.client.post(
            "/auth/login",
            json={"email": "user@test.com", "password": "errada"},
        )
        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.json["code"], "LOGIN_FAILED")

    def test_login_exige_json(self):
        response = self.client.post("/auth/login", data="email=user@test.com")
        self.assertEqual(response.status_code, 400)
        self.assertEqual(response.json["code"], "INVALID_CONTENT_TYPE")

    def test_verificacao_exige_token(self):
        response = self.client.get("/auth/verify")
        self.assertEqual(response.status_code, 400)
        self.assertEqual(response.json["code"], "MISSING_TOKEN")

    def test_rota_protegida_exige_autorizacao(self):
        response = self.client.get("/safra/safra-1")
        self.assertEqual(response.status_code, 401)
        self.assertEqual(response.json["code"], "MISSING_AUTH_HEADER")

    @patch(
        "routes.auth_routes.auth_service.register",
        return_value=(True, {"token": "token"}, None),
    )
    def test_registro(self, register):
        response = self.client.post(
            "/auth/register",
            json={"name": "User", "email": "user@test.com", "password": "12345"},
        )
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json["token"], "token")
        register.assert_called_once_with("User", "user@test.com", "12345")


if __name__ == "__main__":
    unittest.main()
