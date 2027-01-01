"""Local release preflight regression tests."""
import importlib.util
import plistlib
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("release_check", Path(__file__).resolve().parents[1] / "scripts/check-release.py")
release_check = importlib.util.module_from_spec(spec)
spec.loader.exec_module(release_check)


class ReleaseCheckTests(unittest.TestCase):
    def test_missing_and_complete_configuration(self):
        with tempfile.TemporaryDirectory() as folder:
            app = Path(folder)
            self.assertTrue(release_check.check(app))
            info = {"CommunityAPIBaseURL": "https://api.mx.test", "CommunityPrivacyURL": "https://privacy.mx.test",
                    "CommunityTermsURL": "https://terms.mx.test", "CommunitySupportEmail": "support@mx.test",
                    "NSLocationWhenInUseUsageDescription": "Nearby places", "CFBundleIdentifier": "test.app",
                    "CFBundleVersion": "1", "CFBundleIcons": {"primary": True}}
            (app / "Info.plist").write_bytes(plistlib.dumps(info))
            (app / "PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps({
                "NSPrivacyAccessedAPITypes": ["reason"], "NSPrivacyCollectedDataTypes": ["data"]}))
            self.assertEqual(release_check.check(app), [])
            info["CommunityAPIBaseURL"] = "http://localhost:8080"
            info["CommunitySupportEmail"] = ""
            (app / "Info.plist").write_bytes(plistlib.dumps(info))
            self.assertEqual(len(release_check.check(app)), 2)
