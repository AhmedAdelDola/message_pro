import plistlib
import unittest

from configure_google_ios import BUNDLE, INFO, SERVER, configure


class GoogleConfigTest(unittest.TestCase):
    client = "547711081497-testonly.apps.googleusercontent.com"

    def test_runner_matches_flutter(self):
        info = plistlib.loads(INFO.read_bytes())
        flutter = (INFO.parents[2] / 'lib/ui/screens/auth/login_screen.dart').read_text()
        self.assertIn("'" + info["GIDClientID"] + "'", flutter)
        self.assertIn("'" + SERVER + "'", flutter)
        expected = dict(info)
        expected["CFBundleURLTypes"] = list(info["CFBundleURLTypes"])
        configure(expected, {"CLIENT_ID": info["GIDClientID"]})
        self.assertEqual(info, expected)

    def test_round_trip_preserves_other_callbacks(self):
        data = plistlib.loads(INFO.read_bytes())
        other = {"CFBundleURLSchemes": ["messagepro"]}
        data["CFBundleURLTypes"] = [other]
        source = {"BUNDLE_ID": BUNDLE, "CLIENT_ID": self.client}
        configure(data, source)
        configure(data, source)
        result = plistlib.loads(plistlib.dumps(data))
        self.assertEqual(result["GIDClientID"], self.client)
        self.assertEqual(result["GIDServerClientID"], SERVER)
        first, second = result["CFBundleURLTypes"]
        self.assertEqual(first, other)
        self.assertEqual(second["CFBundleURLSchemes"],
                         ["com.googleusercontent.apps.547711081497-testonly"])

    def test_invalid_clients_leave_settings_untouched(self):
        for source in [{}, {"CLIENT_ID": SERVER}, {"CLIENT_ID": "1-x.apps.googleusercontent.com"},
                       {"CLIENT_ID": self.client, "BUNDLE_ID": "wrong"},
                       {"CLIENT_ID": self.client, "REVERSED_CLIENT_ID": "wrong"}]:
            data = {}
            with self.assertRaises(ValueError):
                configure(data, source)
            self.assertEqual(data, {})
