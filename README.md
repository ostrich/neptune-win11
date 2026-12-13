# neptune-win11

`neptune-win11` creates a GPU-accelerated Windows 11 virtual machine on Linux
without PCI GPU passthrough.

> [!NOTE]
> **Current status · v0.2 · Experimental**
>
> - **Clean installs** set up Windows 11 Pro and its graphics drivers unattended from a Windows 11 x64 ISO.
> - **Direct3D 11, Direct3D 12, Vulkan and OpenGL 4.6** passed [x64 graphics checks](#guest-graphics) on the first accelerated boot of Windows 11 Pro 25H2 on NVIDIA. No per-app setup was needed.
> - **Desktop access** works on AMD and NVIDIA hosts under Wayland. The full clean-install graphics checks are still pending on AMD and Windows 11 26H2.
>
> [Install and run](#install-and-run) · [Upgrading from v0.1](#existing-vms) requires a guest driver update.

The VM runs in a rootless Podman container. Its disk and settings persist
in `~/.local/share/neptune-win11` by default. The build tools stay in the
container build environment, and the guest drivers install inside Windows.

Credit to the contributors behind [UTM QEMU](https://github.com/utmapp/qemu),
[UTM virglrenderer](https://github.com/utmapp/virglrenderer),
[UTM Mesa](https://github.com/utmapp/mesa),
[osy/dxvk](https://github.com/osy/dxvk) and
[osy/vkd3d-proton](https://github.com/osy/vkd3d-proton), and to [neuromaniacMD's Linux KVM
report](https://github.com/utmapp/UTM/issues/7812) for documenting the AMD/RADV
setup and Linux SPICE/GBM fix.

## Requirements

- Linux x86-64 with KVM available to your user
- Podman 5 or newer with a rootless OCI runtime such as `crun`
- A Vulkan-capable GPU and accessible DRM render node
- NVIDIA Container Toolkit on NVIDIA hosts
- A Wayland session for the viewer
- Internet access for the image build and guest tools download
- A Windows 11 x86-64 ISO containing Windows 11 Pro

Download the [Windows 11 x64 multi-edition ISO](https://www.microsoft.com/en-us/software-download/windows11)
from Microsoft. The installer selects Windows 11 Pro from it. The ISO you
supply determines the initial Windows release. You can also find older
releases on the [Massgrave Windows 11 download page](https://massgrave.dev/windows_11_links).

With a working GPU driver installed, append the packages for your GPU to
the command for your distribution. Use a package source with Podman 5 or newer.

| Distribution | Install command | AMD | NVIDIA |
| --- | --- | --- | --- |
| Arch Linux | `sudo pacman -S --needed podman crun` | `mesa vulkan-radeon` | `nvidia-container-toolkit` |
| Debian / Ubuntu | `sudo apt update && sudo apt install podman crun` | `mesa-vulkan-drivers` | `nvidia-container-toolkit` |
| Fedora | `sudo dnf install podman crun` | `mesa-vulkan-drivers` | `nvidia-container-toolkit` |

For NVIDIA, first enable the [apt repository](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html#with-apt-ubuntu-debian)
on Debian or Ubuntu, or the [RPM repository](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html#with-dnf-rhel-centos-fedora-amazon-linux)
on Fedora.

The project does not invoke your host package manager or modify `/etc`.

## Install and run

If you already have a VM, read [Existing VMs](#existing-vms) before
rebuilding the default image.

Build the image and check KVM, host Vulkan access and the bundled graphics
components. This check runs inside the container before Windows is installed.

```sh
./neptune-win11 build
./neptune-win11 container-doctor
```

Use the same ISO for both steps. If you prepared media with an older image,
run `prepare` again before installing.

```sh
./neptune-win11 prepare /path/to/windows-11.iso
./neptune-win11 install /path/to/windows-11.iso
```

Windows Setup reboots several times. The installer reports progress every
30 seconds, configures the drivers at first sign-in and shuts down the VM.
Wait for confirmation that the installer verified the guest completion
marker. If setup fails, run `./neptune-win11 status` for the error. Windows
records the guest setup script's output in `C:\neptune-unattended.log`.

Start the VM with acceleration and open the viewer. The installation discs
are no longer needed.

```sh
./neptune-win11 start
```

If Windows prompts you to sign in, use `neptune` with the initial password
`password`. Change it after signing in.

Use another terminal to check the VM state or request a clean shutdown.

```sh
./neptune-win11 status
./neptune-win11 stop
```

## Existing VMs

Rebuilding the image updates the host graphics stack. It leaves the
drivers inside an existing Windows installation unchanged. The automatic
Venus and Zink installation runs only during Windows setup.

**Driver compatibility.** This image uses Neptune wire protocol 2. Guests
installed with UTM guest tools 0.1.273 use protocol 1. Keep the old image
until you install the 0.1.274 graphics driver in that guest or create a
separate VM.

To try a clean installation alongside an existing VM, set these variables
in a shell before following [Install and run](#install-and-run). Choose
unused names and an empty state directory. Use the same settings in every
terminal that manages the new VM.

```sh
export NEPTUNE_IMAGE=localhost/neptune-win11:clean
export NEPTUNE_CONTAINER_NAME=neptune-win11-clean
export NEPTUNE_STATE_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/neptune-win11-clean"
```

## Remove a VM

To remove the VM and start over, run `./neptune-win11 clean`. It shows the
container, image, and state directory, then requires you to type `clean` in a
terminal. This permanently deletes the Windows disk, TPM state, generated
media, logs, the named Podman container, and the named image. It leaves the
Windows ISO you supplied and Podman's shared build cache and base images
alone. Set the same `NEPTUNE_STATE_DIR`, `NEPTUNE_CONTAINER_NAME`, and
`NEPTUNE_IMAGE` overrides used to create the VM when cleaning it.

## Guest graphics

These x64 checks passed on the first accelerated boot of a clean Windows 11
Pro 25H2 installation on an NVIDIA host. Applications used the default
Windows driver selection.

| Windows API | Graphics path | Verified result |
| --- | --- | --- |
| Direct3D 11 | Neptune and DXVK | Cleared a render target and read back the expected pixel |
| Direct3D 12 | Neptune and VKD3D-Proton | Rendered a visible triangle, verified pixel colors and presented 120 frames |
| Vulkan | Mesa Venus | Detected the host GPU and confirmed that submitted work completed |
| OpenGL | Mesa Zink over Venus | Created an OpenGL 4.6 compatibility context and verified a rendered pixel |

The same clean-install checks have yet to be run on AMD hosts or Windows
11 26H2. The bundled Mesa drivers are x64 only.

### How the drivers are installed

The image build downloads Microsoft SDK and WDK headers from NuGet,
verifies both package hashes and cross-compiles the two Mesa drivers.
The build tools and headers stay in the builder. Windows Setup receives
the DLLs on a read-only disc that is attached only during installation.

At first sign-in, setup installs the signed VirtIO package, copies the
Mesa drivers to `C:\Program Files\Neptune\Graphics` and registers them
for the VirtIO display adapter. It leaves the Windows loaders and 32-bit
driver registrations alone. Applications that ship their own OpenGL DLL
or override Vulkan driver selection can bypass these defaults.

## Data and configuration

VM data is stored in `$XDG_DATA_HOME/neptune-win11`, or
`~/.local/share/neptune-win11` when `XDG_DATA_HOME` is unset. The installer
creates a dynamically allocated 128 GiB disk at `vm/windows.qcow2`. The
latest installation screenshot is saved to `logs/install-progress.ppm`
under the same state directory.

| Launcher variable | Default | Purpose |
| --- | --- | --- |
| `NEPTUNE_STATE_DIR` | `$XDG_DATA_HOME/neptune-win11` | VM disk, firmware state, media and logs |
| `NEPTUNE_CONTAINER_NAME` | `neptune-win11-vm` | Running VM container |
| `NEPTUNE_IMAGE` | `localhost/neptune-win11:dev` | Container image name |

The container defaults to 8 virtual CPUs, 8 GiB of RAM and a 30-second
progress interval. The launcher does not pass host values of
`NEPTUNE_CPUS`, `NEPTUNE_RAM` or `NEPTUNE_PROGRESS_INTERVAL` into the
container.

## Source revisions

| Component | Revision |
| --- | --- |
| DXVK | `389d26b360b0080f4ffe816779960745434aef6a` |
| [VKD3D-Proton](https://github.com/osy/vkd3d-proton) | `a8b7cd423d85ff2759a395fd12aae9f0bf123dcc` |
| virglrenderer | `dd0652b13e589c4c124ea79123a3adcd85173f4f` |
| QEMU | `8ab298bc52158e52bbaf91b7f91b75d46d7384c9` |
| [UTM Mesa](https://github.com/utmapp/mesa) (Venus and Zink) | `68b837cda82b83e4778f60dc40b471b0545ea9c3` |

The guest driver build uses Microsoft.Windows.SDK.CPP and Microsoft.Windows.WDK.x64
version `10.0.26100.6584`.

The virglrenderer pin comes from UTM's `macos-next` branch, which includes
the Linux Neptune backend. DXVK and virglrenderer use the directx-native
ABI. The matching [UTM guest tools 0.1.274 ISO](https://github.com/utmapp/qemu/releases/download/v10.0.12-utm/utm-guest-tools-0.1.274.iso)
is verified against its SHA-256 digest during preparation.
