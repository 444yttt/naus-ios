import runpy
import unittest
from pathlib import Path

validate = runpy.run_path(str(Path(__file__).with_name("check-archive.py")))["validate"]


class ArchiveTests(unittest.TestCase):
    def setUp(self):
        identifier = "studio.naus.app"
        signed = "ABCDE12345." + identifier
        info = dict(CFBundleVersion="4", CFBundleShortVersionString="0.3.1")
        self.parent = {"application-identifier": signed,
                       "com.apple.developer.team-identifier": "TEAM123456",
                       "com.apple.developer.associated-domains": ["applinks:naus.studio", "appclips:naus.studio"]}
        self.child = {**self.parent, "application-identifier": signed + ".Clip",
                      "com.apple.developer.parent-application-identifiers": [signed],
                      "com.apple.developer.on-demand-install-capable": True,
                      "com.apple.developer.associated-domains": ["appclips:naus.studio"]}
        self.app = (dict(info, CFBundleIdentifier=identifier), self.parent)
        self.clip = (dict(info, CFBundleIdentifier=identifier + ".Clip", NSAppClip={}), self.child)

    def test_prefix_is_independent_of_team(self):
        self.assertEqual(validate(self.app, self.clip, 3), "ABCDE12345")

    def test_missing_entitlement(self):
        for bundle in (self.parent, self.child):
            for key in list(bundle):
                with self.subTest(key=key):
                    value = bundle.pop(key)
                    with self.assertRaises(ValueError):
                        validate(self.app, self.clip)
                    bundle[key] = value

    def test_build_numbers(self):
        with self.assertRaises(ValueError):
            validate(self.app, self.clip, 4)
        self.clip[0]["CFBundleVersion"] = "5"
        with self.assertRaises(ValueError):
            validate(self.app, self.clip)


if __name__ == "__main__":
    unittest.main()
