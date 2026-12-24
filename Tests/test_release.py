import json
from pathlib import Path
import plistlib
import struct
import tempfile
import unittest
from zipfile import ZipFile

from Scripts.package_ipa import package_ipa


ROOT = Path(__file__).resolve().parents[1]


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        root = Path(self.temp.name)
        self.app = root / "VectorAR.app"
        self.app.mkdir()
        self.output = root / "Artifacts" / "VectorAR-unsigned.ipa"
        self.info = {
            "CFBundlePackageType": "APPL",
            "CFBundleExecutable": "VectorAR",
            "CFBundleSupportedPlatforms": ["iPhoneOS"],
        }
        self.write_plist()
        (self.app / "VectorAR").write_bytes(b"synthetic executable fixture")
        (self.app / "VectorAR").chmod(0o755)

    def write_plist(self):
        (self.app / "Info.plist").write_bytes(plistlib.dumps(self.info))

    def test_payload_and_contents(self):
        (self.app / "resource.txt").write_text("test", encoding="utf-8")
        package_ipa(self.app, self.output)
        with ZipFile(self.output) as archive:
            self.assertIsNone(archive.testzip())
            self.assertEqual(len(archive.namelist()), 4)
            self.assertEqual(archive.read("Payload/VectorAR.app/resource.txt"), b"test")
            self.assertEqual(archive.read("Payload/VectorAR.app/Info.plist"), plistlib.dumps(self.info))

    def test_rejects_simulator(self):
        self.info["CFBundleSupportedPlatforms"] = ["iPhoneSimulator"]
        self.write_plist()
        with self.assertRaises(ValueError):
            package_ipa(self.app, self.output)
        self.assertFalse(self.output.exists())

    def test_rejects_missing_executable(self):
        (self.app / "VectorAR").unlink()
        with self.assertRaises(ValueError):
            package_ipa(self.app, self.output)
        self.assertFalse(self.output.exists())

    def test_rejects_provisioned_bundle(self):
        (self.app / "embedded.mobileprovision").touch()
        with self.assertRaises(ValueError):
            package_ipa(self.app, self.output)
        self.assertFalse(self.output.exists())

    def test_rejects_signed_bundle(self):
        (self.app / "_CodeSignature").mkdir()
        with self.assertRaises(ValueError):
            package_ipa(self.app, self.output)
        self.assertFalse(self.output.exists())


class ProjectFilesTests(unittest.TestCase):
    def test_permission_declarations(self):
        with (ROOT / "App/Info.plist").open("rb") as source:
            info = plistlib.load(source)
        self.assertTrue(info["NSCameraUsageDescription"])
        # Un permesso chiesto e mai usato e' motivo di rifiuto nella revisione di Apple.
        self.assertNotIn("NSLocalNetworkUsageDescription", info)
        self.assertNotIn("NSBonjourServices", info)
        # Inglese per chi non ha ne' italiano ne' inglese.
        self.assertEqual(info["CFBundleDevelopmentRegion"], "en")
        self.assertEqual(info["CFBundleLocalizations"], ["it", "en"])

    def test_app_icon_is_opaque_1024(self):
        folder = ROOT / "Resources/Assets.xcassets/AppIcon.appiconset"
        image = json.loads((folder / "Contents.json").read_text(encoding="utf-8"))["images"][0]
        self.assertEqual(image["size"], "1024x1024")
        with (folder / image["filename"]).open("rb") as icon:
            self.assertEqual(icon.read(8), b"\x89PNG\r\n\x1a\n")
            _, kind, width, height, _, color_type = struct.unpack(">I4sIIBB", icon.read(18))
        self.assertEqual(kind, b"IHDR")
        self.assertEqual((width, height), (1024, 1024))
        self.assertEqual(color_type, 2)  # RGB, senza canale alfa.
