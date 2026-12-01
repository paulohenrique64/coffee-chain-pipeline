import unittest
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[1] / "models"))
from blockchain import Blockchain  # noqa: E402


class BlockchainTest(unittest.TestCase):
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


if __name__ == "__main__":
    unittest.main()
