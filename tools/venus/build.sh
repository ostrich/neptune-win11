#!/bin/bash
# Cross-compile both x64 ICDs from the same UTM Mesa tree in the builder.
set -euo pipefail
export SOURCE_DATE_EPOCH=0
cd /build/guest

# Only the DDK headers missing from MinGW are needed. Keep the SDK and
# WDK packages and all their headers out of the runtime image.
for package in sdk.cpp wdk.x64; do
    name=microsoft.windows.$package
    url=https://api.nuget.org/v3-flatcontainer/$name/$KIT_VERSION
    curl -fsSL --retry 3 "$url/$name.$KIT_VERSION.nupkg" -o "$package.zip"
done
sha256sum -c <<'SUMS'
5d31b38205bdd9ac761b4cb39fbbc6b7209b01c11194324afc674d7d119483a0  sdk.cpp.zip
c393d03dfb640b5c92f546b32f6770ef68cd3aaf691956e7d66d8e2c28a1b55e  wdk.x64.zip
SUMS
for package in sdk.cpp wdk.x64; do
    bsdtar -xf "$package.zip" 'c/Include/*/um/*' 'c/Include/*/shared/*'
done
wdk=$PWD/c/Include/10.0.26100.0
cat >mingw.ini <<CROSS
[binaries]
c = 'x86_64-w64-mingw32-gcc'
cpp = 'x86_64-w64-mingw32-g++'
ar = 'x86_64-w64-mingw32-ar'
strip = 'x86_64-w64-mingw32-strip'
windres = 'x86_64-w64-mingw32-windres'

[host_machine]
system = 'windows'
cpu_family = 'x86_64'
cpu = 'x86_64'
endian = 'little'

[properties]
needs_exe_wrapper = true

[built-in options]
c_args = ['-idirafter', '$wdk/shared', '-idirafter', '$wdk/um']
cpp_args = ['-idirafter', '$wdk/shared', '-idirafter', '$wdk/um']
CROSS

meson setup build /src/mesa --cross-file mingw.ini --buildtype=release \
    -Dplatforms=windows -Dgallium-drivers=zink -Dvulkan-drivers=virtio \
    -Dgallium-wgl-dll-name=neptune_gl -Dopengl=true -Degl=disabled \
    -Dgles1=disabled -Dgles2=disabled -Dglx=disabled -Dzlib=disabled \
    -Dllvm=disabled -Dc_std=c11 -Dc_link_args=-static -Dcpp_link_args=-static
vk=src/virtio/vulkan/vulkan_virtio.dll
gl=src/gallium/targets/wgl/neptune_gl.dll
ninja -C build -j10 "$vk" "$gl"
mkdir drivers
for dll in "$vk" "$gl"; do
    x86_64-w64-mingw32-strip "build/$dll" -o "drivers/${dll##*/}"
done
xorriso -as mkisofs -quiet -J -V NEPTUNE_GPU -o graphics.iso drivers
