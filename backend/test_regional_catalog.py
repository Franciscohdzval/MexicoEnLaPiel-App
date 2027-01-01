"""Checks for the shared editorial catalog and its public IDs."""
import json
from pathlib import Path
import unittest
from .duplicates import CATALOG, title_key
from .server import BUILTINS

ROOT = Path(__file__).resolve().parents[1]
STATES = {
    "Aguascalientes", "Baja California", "Baja California Sur", "Campeche",
    "Chiapas", "Chihuahua", "Ciudad de México", "Coahuila", "Colima",
    "Durango", "Guanajuato", "Guerrero", "Hidalgo", "Jalisco", "Michoacán",
    "Morelos", "Nayarit", "Nuevo León", "Oaxaca", "Puebla", "Querétaro",
    "Quintana Roo", "San Luis Potosí", "Sinaloa", "Sonora", "Tabasco",
    "Tamaulipas", "Tlaxcala", "Veracruz", "Yucatán", "Zacatecas", "Estado de México"
}

class RegionalCatalogTests(unittest.TestCase):
    def setUp(self):
        self.raw = (ROOT / "backend/regional_catalog.json").read_bytes()
        self.entries = json.loads(self.raw)

    def test_all_states_have_a_dish(self):
        covered = {r["region"] for e in self.entries if e["kind"] == "recipe" for r in e["regions"]}
        self.assertEqual(covered, STATES)

    def test_bundle_and_backend_share_ids(self):
        bundle = ROOT / "MexicoEnLaPielApp/Assets.xcassets/RegionalCatalog.dataset/regional_catalog.json"
        self.assertEqual(self.raw, bundle.read_bytes())
        ids = [e["id"] for e in self.entries]
        self.assertEqual(len(ids), len(set(ids)))
        self.assertTrue(set(ids).issubset(BUILTINS))
        self.assertTrue(set(ids).issubset({row[0] for row in CATALOG}))

    def test_content_and_credits(self):
        for entry in self.entries:
            with self.subTest(entry=entry["id"]):
                self.assertIn(entry["kind"], ("recipe", "drink"))
                self.assertTrue(entry["details"] and entry["preparation"] and entry["tags"])
                self.assertTrue(entry["regions"] and (entry["sampleComments"] or entry.get("sources")))
                for location in entry["regions"]:
                    self.assertIn(location["region"], STATES)
                    self.assertTrue(14 <= location["latitude"] <= 33)
                    self.assertTrue(-119 <= location["longitude"] <= -86)
                if entry["imageName"]:
                    credit = entry["photoCredit"]
                    self.assertTrue(credit["source"].startswith(("https://commons.wikimedia.org/", "https://www.flickr.com/")))
                    self.assertTrue(credit["licenseURL"].startswith("https://creativecommons.org/"))
                    self.assertTrue(credit["author"])
                    self.assertNotEqual(credit["title"], "Fish tacos with lemonade.jpg")

    def test_shared_traditions_keep_one_identity(self):
        tacos = next(e for e in self.entries if e["id"] == "tacos-pastor")
        tamales = next(e for e in self.entries if e["id"] == "tamales")
        self.assertGreater(len(tamales["regions"]), 3)
        self.assertGreater(len({c["location"] for c in tacos["sampleComments"]}), 2)
        self.assertEqual(title_key("Tacos al pastor"), title_key("Taco al pastor"))

if __name__ == "__main__":
    unittest.main()
