import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[1] / "models"))
from blockchain import Blockchain  # noqa: E402


def test_cria_bloco_genese():
    blockchain = Blockchain()

    assert len(blockchain.chain) == 1
    assert blockchain.chain[0]["previous_hash"] == "0"


def test_adiciona_dado_com_id_automatico():
    blockchain = Blockchain()
    data = blockchain.add_data({"farm_name": "Fazenda"})

    assert data["id"]
    assert blockchain.pending_data == [data]


def test_mineracao_e_integridade():
    blockchain = Blockchain()
    blockchain.difficulty = 1

    data = blockchain.add_data({"id": "safra-1", "farm_name": "Fazenda"})
    block = blockchain.mine_block()

    assert data["id"] == "safra-1"
    assert block["data"][0] == data
    assert blockchain.chain_valid(blockchain.chain)

    blockchain.chain[0]["timestamp"] = "alterado"
    assert not blockchain.chain_valid(blockchain.chain)


def test_restaura_estado():
    original = Blockchain()
    original.add_data({"id": "safra-1"})

    restored = Blockchain(original.export_state())

    assert restored.chain == original.chain
    assert restored.pending_data == original.pending_data


def test_cadeia_vazia_e_invalida():
    assert not Blockchain().chain_valid([])


def test_endpoint_health():
    sys.path.insert(0, str(Path(__file__).parents[1]))
    from flask import Flask
    from routes import bp

    app = Flask(__name__)
    app.register_blueprint(bp)
    response = app.test_client().get("/health")

    assert response.status_code == 200
    assert response.json["status"] == "ok"
