from pathlib import Path
import tempfile
import unittest

from neptune_win11.media import GUEST_TOOLS_ISO
from neptune_win11.state import InstallState
from neptune_win11.vm import format_elapsed, install_windows


class InstallMediaTest(unittest.TestCase):
    def test_rejects_stale_guest_tools_before_creating_vm(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            state = root / "state.json"
            InstallState(phase="media-ready").save(state)
            iso = root / "windows.iso"
            iso.touch()
            media = root / "media"
            media.mkdir()
            (media / "unattend.img").touch()
            old = media / "utm-guest-tools-0.1.273.iso"
            old.write_bytes(b"old driver")
            for renamed in (False, True):
                with self.subTest(renamed=renamed):
                    if renamed:
                        old.rename(media / GUEST_TOOLS_ISO)
                    with self.assertRaisesRegex(ValueError, "Run prepare again"):
                        install_windows(iso, root, state)
                    self.assertFalse((root / "vm").exists())
                    self.assertEqual(InstallState.load(state).phase, "media-ready")


class VmProgressTest(unittest.TestCase):
    def test_formats_elapsed_time(self) -> None:
        self.assertEqual(format_elapsed(0), "00:00:00")
        self.assertEqual(format_elapsed(65.9), "00:01:05")
        self.assertEqual(format_elapsed(7384), "02:03:04")

    def test_clamps_negative_elapsed_time(self) -> None:
        self.assertEqual(format_elapsed(-1), "00:00:00")


if __name__ == "__main__":
    unittest.main()
