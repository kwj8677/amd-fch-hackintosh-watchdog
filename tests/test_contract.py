"""Check cross-language constants and captured-result parsing without firmware."""
import hashlib
from pathlib import Path
import re
import struct
import sys
import unittest
import uuid

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "macos"))
import verify


class Contract(unittest.TestCase):
    def test_driver_pin(self):
        digest, filename = (ROOT / "release/SHA256SUMS").read_text().split()
        image = ROOT / "release" / filename
        self.assertEqual(hashlib.sha256(image.read_bytes()).hexdigest(), digest)
        self.assertIn(digest, (ROOT / "windows/example.psd1").read_text())
        self.assertIn(filename, (ROOT / "windows/Guard-Template.ps1").read_text())

    def test_namespaces(self):
        c = (ROOT / "efi/efi.c").read_text()
        ps = (ROOT / "windows/Guard-Template.ps1").read_text()
        protocol = (ROOT / "docs/architecture.md").read_text()
        for name in ("han", "oc"):
            line = next(row for row in c.splitlines() if row.startswith("static Guid " + name + "="))
            fields = [int(n, 0) for n in re.findall(r"0x[0-9a-f]+|[0-9]+", line)]
            guid = str(uuid.UUID(bytes_le=struct.pack("<IHH8B", *fields))).upper()
            self.assertIn(guid, ps)
            self.assertIn(guid, protocol)
            if name == "han":
                self.assertEqual(verify.RESULT_NAME, guid + ":HanResult")
        for variable in re.findall('L"([a-zA-Z]+)"', c):
            self.assertIn(variable, ps)
            self.assertIn(variable, protocol)

    def test_initial_snapshot(self):
        for mode, sample in [(1, 58), (2, 1198)]:
            request = bytes([mode]) + bytes(range(16))
            raw = request + struct.pack("<BIII", 1, 0, 1, sample)
            self.assertEqual(verify.verify(raw, request.hex()), sample)
            for invalid in (raw[:-1], bytes(30), raw[:17] + bytes([2]) + raw[18:],
                            raw[:22] + bytes(8), raw[:26] + bytes(4)):
                with self.assertRaises(ValueError):
                    verify.verify(invalid, request.hex())


if __name__ == "__main__":
    unittest.main()
