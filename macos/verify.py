"""Read-only check of the trial's live plist and EFI snapshot."""
import argparse
import hashlib
import pathlib
import plistlib
import re
import struct
import subprocess

RESULT_NAME = "78F63922-7812-4EFD-9223-757EEEDC2810:HanResult"


def verify(raw, request):
    if not isinstance(raw, bytes) or len(raw) != 30 or raw[:17].hex() != request.lower():
        raise ValueError("Missing, malformed or unrelated result")
    stage, pm, control, count = struct.unpack_from("<BIII", raw, 17)
    limit = {1: 60, 2: 1200}[raw[0]]
    if stage != 1 or control & 15 != 1 or not limit - 5 <= count < limit:
        raise ValueError("Unexpected stage, control or initial sample")
    return count


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("request", help="34 hex digits printed by Arm")
    parser.add_argument("config", type=pathlib.Path)
    parser.add_argument("sha256")
    args = parser.parse_args()
    if not re.fullmatch("0[12][a-fA-F0-9]{32}", args.request):
        parser.error("bad request")
    if hashlib.sha256(args.config.read_bytes()).hexdigest() != args.sha256.lower():
        parser.error("candidate mismatch")
    data = subprocess.check_output(["/usr/sbin/nvram", "-x", RESULT_NAME])
    values = {k.lower(): v for k, v in plistlib.loads(data).items()}
    sample = verify(values.get(RESULT_NAME.lower()), args.request)
    print(f"stage=1 initial_seconds={sample} request={args.request}")
