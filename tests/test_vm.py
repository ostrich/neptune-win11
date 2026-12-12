from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from neptune_win11 import vm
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


class SeedTest(unittest.TestCase):
    def setUp(self) -> None:
        self.seed = Path("unattend.img")
        templates = Path(__file__).resolve().parents[1] / "unattended"
        self.files = {"setup.ps1": (templates / "setup.ps1").read_bytes()}
        self.enterContext(patch.object(vm, "TEMPLATE_ROOT", templates))
        self.enterContext(patch.object(vm, "read_seed_file", lambda seed, name: self.files.get(name)))

    def test_requires_current_setup_script(self) -> None:
        vm.validate_seed(self.seed)
        self.files["setup.ps1"] = b"older setup"
        with self.assertRaisesRegex(ValueError, "Run prepare again"):
            vm.validate_seed(self.seed)

    def test_requires_unused_seed(self) -> None:
        for marker in ("complete.txt", "failed.txt"):
            with self.subTest(marker=marker), patch.dict(self.files, {marker: b""}):
                with self.assertRaisesRegex(ValueError, "used unattended media"):
                    vm.validate_seed(self.seed)

    def test_requires_completion_and_surfaces_guest_failure(self) -> None:
        for value in (None, b"", b"incomplete"):
            with self.subTest(value=value):
                if value is not None:
                    self.files["complete.txt"] = value
                with self.assertRaisesRegex(RuntimeError, "completion marker"):
                    vm.installation_result(self.seed)
        self.files["complete.txt"] = b"Completed: today\r\n"
        self.assertEqual(vm.installation_result(self.seed), "Completed: today")
        self.files["failed.txt"] = "missing graphics disc".encode("utf-8-sig")
        with self.assertRaisesRegex(RuntimeError, "setup failed: missing graphics disc"):
            vm.installation_result(self.seed)


class VmProgressTest(unittest.TestCase):
    def test_formats_elapsed_time(self) -> None:
        self.assertEqual(format_elapsed(0), "00:00:00")
        self.assertEqual(format_elapsed(65.9), "00:01:05")
        self.assertEqual(format_elapsed(7384), "02:03:04")

    def test_clamps_negative_elapsed_time(self) -> None:
        self.assertEqual(format_elapsed(-1), "00:00:00")


if __name__ == "__main__":
    unittest.main()
