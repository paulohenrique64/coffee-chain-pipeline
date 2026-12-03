from unittest.mock import patch


def test_health(client):
    response = client.get("/health")
    assert response.status_code == 200
    assert response.json["status"] == "ok"


@patch("routes.auth_routes.auth_service.login", return_value=(True, "token", None))
def test_login(login, client):
    response = client.post(
        "/auth/login", json={"email": "user@test.com", "password": "12345"}
    )
    assert response.status_code == 200
    assert response.json["token"] == "token"
    login.assert_called_once_with("user@test.com", "12345")


def test_login_invalido(client):
    response = client.post(
        "/auth/login", json={"email": "invalido", "password": "12345"}
    )
    assert response.status_code == 400
    assert response.json["code"] == "VALIDATION_ERROR"


@patch(
    "routes.auth_routes.auth_service.login",
    return_value=(False, None, {"message": "Não autorizado", "status": 401}),
)
def test_login_recusado(_, client):
    response = client.post(
        "/auth/login", json={"email": "user@test.com", "password": "errada"}
    )
    assert response.status_code == 401
    assert response.json["code"] == "LOGIN_FAILED"


def test_login_exige_json(client):
    response = client.post("/auth/login", data="email=user@test.com")
    assert response.status_code == 400
    assert response.json["code"] == "INVALID_CONTENT_TYPE"


def test_verificacao_exige_token(client):
    response = client.get("/auth/verify")
    assert response.status_code == 400
    assert response.json["code"] == "MISSING_TOKEN"


def test_rota_protegida_exige_autorizacao(client):
    response = client.get("/safra/safra-1")
    assert response.status_code == 401
    assert response.json["code"] == "MISSING_AUTH_HEADER"


@patch(
    "routes.auth_routes.auth_service.register",
    return_value=(True, {"token": "token"}, None),
)
def test_registro(register, client):
    response = client.post(
        "/auth/register",
        json={"name": "User", "email": "user@test.com", "password": "12345"},
    )
    assert response.status_code == 200
    assert response.json["token"] == "token"
    register.assert_called_once_with("User", "user@test.com", "12345")


@patch("routes.health_routes.requests.get")
def test_dependencias_ok(get, client):
    get.return_value.status_code = 200
    response = client.get("/health/dependencies")
    assert response.status_code == 200
    assert response.json == {"gateway": "ok", "auth": "ok", "blockchain": "ok"}


@patch("routes.health_routes.requests.get")
def test_dependencias_indisponiveis(get, client):
    import requests

    get.side_effect = requests.exceptions.ConnectionError()
    response = client.get("/health/dependencies")
    assert response.status_code == 503
    assert response.json["auth"] == "unreachable"
