import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[1] / "models"))
from blockchain import Blockchain  # noqa: E402


class BlockchainTest(unittest.TestCase):
    def test_cria_bloco_genese(self):
        blockchain = Blockchain()

        self.assertEqual(len(blockchain.chain), 1)
        self.assertEqual(blockchain.chain[0]["previous_hash"], "0")

    def test_adiciona_dado_com_id_automatico(self):
        blockchain = Blockchain()
        data = blockchain.add_data({"farm_name": "Fazenda"})

        self.assertTrue(data["id"])
        self.assertEqual(blockchain.pending_data, [data])

    def test_mineracao_e_integridade(self):
        blockchain = Blockchain()
        blockchain.difficulty = 1

        data = blockchain.add_data({"id": "safra-1", "farm_name": "Fazenda"})
        block = blockchain.mine_block()

        self.assertEqual(data["id"], "safra-1")
        self.assertEqual(block["data"][0], data)
        self.assertTrue(blockchain.chain_valid(blockchain.chain))

        blockchain.chain[0]["timestamp"] = "alterado"
        self.assertFalse(blockchain.chain_valid(blockchain.chain))

    def test_restaura_estado(self):
        original = Blockchain()
        original.add_data({"id": "safra-1"})

        restored = Blockchain(original.export_state())

        self.assertEqual(restored.chain, original.chain)
        self.assertEqual(restored.pending_data, original.pending_data)

    def test_cadeia_vazia_e_invalida(self):
        self.assertFalse(Blockchain().chain_valid([]))


if __name__ == "__main__":
    unittest.main()
