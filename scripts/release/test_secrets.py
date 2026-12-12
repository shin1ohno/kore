import base64
import importlib.util
import os
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location("secrets_mod", Path(__file__).with_name("release_secrets.py"))
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

PEM = "-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----\n"


def good_env():
    return {
        "GITHUB_REF": "refs/heads/main",
        "ASC_KEY_ID": "ABC123",
        "ASC_ISSUER_ID": "00000000-0000-0000-0000-000000000000",
        "ASC_KEY_P8": PEM,
        "APPLE_TEAM_ID": "AL9567565U",
        "DEVELOPER_ID_P12_BASE64": base64.b64encode(b"p12").decode(),
        "DEVELOPER_ID_P12_PASSWORD": "pw",
    }


class ValidateTests(unittest.TestCase):
    def test_accepts_complete_environment(self):
        mod.validate(good_env())

    def test_rejects_non_main_ref(self):
        env = good_env()
        env["GITHUB_REF"] = "refs/heads/feature"
        with self.assertRaisesRegex(ValueError, "main"):
            mod.validate(env)

    def test_rejects_each_missing_secret(self):
        for name in mod.REQUIRED:
            env = good_env()
            del env[name]
            with self.assertRaisesRegex(ValueError, name):
                mod.validate(env)

    def test_rejects_non_pem_key(self):
        env = good_env()
        env["ASC_KEY_P8"] = "not a key"
        with self.assertRaises(ValueError):
            mod.validate(env)

    def test_rejects_bad_base64(self):
        env = good_env()
        env["DEVELOPER_ID_P12_BASE64"] = "***"
        with self.assertRaises(ValueError):
            mod.validate(env)

    def test_rejects_bad_team_id(self):
        env = good_env()
        env["APPLE_TEAM_ID"] = "short"
        with self.assertRaises(ValueError):
            mod.validate(env)


class MaterializeTests(unittest.TestCase):
    def test_writes_private_files(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = good_env()
            env["RUNNER_TEMP"] = tmp
            mod.materialize(env)
            root = Path(tmp) / mod.DIRECTORY
            self.assertEqual(os.stat(root).st_mode & 0o777, 0o700)
            self.assertEqual(os.stat(root / "AuthKey.p8").st_mode & 0o777, 0o600)
            self.assertEqual((root / "developer-id.p12").read_bytes(), b"p12")


if __name__ == "__main__":
    unittest.main()
