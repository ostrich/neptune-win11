# UI navigation notes

## Reach the accelerated Windows desktop

- Last verified: Windows 11 25H2 at 1280x800 in a Wayland session with
  rootless Podman.
- Starting state: `./neptune-win11 status` reports `installed` or `stopped`,
  and no `neptune-win11-vm` container is running.
- Run `./neptune-win11 start`. Identify the `remote-viewer` window titled
  `neptune-win11`; the launcher starts it inside the container through the
  host Wayland socket.
- Readiness check: require visible Windows desktop content in the viewer. A
  connected black window is not ready. QMP `screendump` is not a valid check
  for this GL-backed path: it reports **Display output is not active** even
  while SPICE readback is rendering the desktop correctly.
- Recovery: if the viewer closes while the named container remains running,
  stop the VM with `./neptune-win11 stop` before restarting. Automatic viewer
  reconnection is not implemented yet.
- Shutdown: run `./neptune-win11 stop`. The launcher requests an ACPI shutdown
  and waits for the guest and container to exit.
- Verified scope: AMD and NVIDIA hosts under Wayland. Host X11, additional
  resolutions, and viewer reconnection remain untested.

## Check a clean or updated guest in an isolated viewer

Verified 2026-12-12 with private Xvfb displays at default scaling.
The clean Windows 11 Pro 25H2 install used a 1920×1200 display.
The updated Windows 11 Pro 26H2 guest used a 1600×1000 display with
remote-viewer 11.0. Both used a private X socket and authorization file
mounted into the container. The normal launcher uses Wayland.

1. Locate the visible SPICE window by its `neptune-win11` title prefix.
   The clean guest signed in automatically on its first accelerated boot.
   If the lock screen appears, press Enter and verify the account and
   password prompt before signing in.
2. Wait for the desktop and taskbar. Press Win+R and verify that Run is open
   with the Open field focused. The test checked the build with `ver` in a guest batch file.
   For removable media, use `powershell -NoExit Get-Volume` and identify
   the drive by label each time. A raw NTFS image without a partition table
   did not receive a drive letter. A USB disk with an MBR and NTFS partition did.
3. For automated input use QMP `send-key` on the selected VM's
   `vm/qmp.sock` (`meta_l` + `r` for Run). Check the viewer after each
   transition. If a dialog is unexpected, dismiss it and reacquire the
   desktop before continuing. Close the command window with `exit`.
