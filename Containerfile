FROM docker.io/library/archlinux:base AS build-base

RUN pacman -Syu --noconfirm --needed \
      base-devel \
      cmake \
      curl \
      dosfstools \
      edk2-ovmf \
      git \
      glib2 \
      glslang \
      gnutls \
      libaio \
      libcap-ng \
      libdrm \
      libepoxy \
      libjpeg-turbo \
      libpng \
      libseccomp \
      libslirp \
      liburing \
      libusb \
      libx11 \
      libxcb \
      libxext \
      libxkbcommon \
      libxml2 \
      mesa \
      meson \
      mtools \
      ninja \
      openssl \
      p7zip \
      pipewire \
      pixman \
      pkgconf \
      python \
      spice \
      spice-protocol \
      swtpm \
      usbredir \
      virt-viewer \
      vulkan-headers \
      vulkan-icd-loader \
      vulkan-tools \
      wayland \
      wayland-protocols \
      wimlib \
      zstd \
    && pacman -Scc --noconfirm

FROM build-base AS builder
ARG DXVK_REV=389d26b360b0080f4ffe816779960745434aef6a
COPY patches/dxvk /patches/dxvk
RUN git clone --filter=blob:none https://github.com/osy/dxvk.git /src/dxvk \
    && git -C /src/dxvk checkout "$DXVK_REV" \
    && git -C /src/dxvk submodule update --init --recursive \
    && git -C /src/dxvk -c user.name='neptune-win11 build' \
         -c user.email='build@localhost' am /patches/dxvk/*.patch \
    && LDFLAGS='-Wl,-rpath,$ORIGIN' meson setup /build/dxvk /src/dxvk \
         --buildtype=release \
         --prefix=/opt/neptune \
         --libdir=lib \
         -Denable_d3d8=false \
         -Denable_d3d9=false \
         -Denable_d3d10=false \
         -Denable_d3d11=true \
         -Denable_dxgi=true \
         -Dnative_glfw=disabled \
         -Dnative_sdl2=disabled \
         -Dnative_sdl3=disabled \
         -Dnative_headless=true \
    && meson compile -C /build/dxvk \
    && meson install -C /build/dxvk

ARG VIRGLRENDERER_REV=dd0652b13e589c4c124ea79123a3adcd85173f4f
COPY patches/virglrenderer /patches/virglrenderer
RUN pacman -Syu --noconfirm --needed python-yaml \
    && git clone --filter=blob:none https://github.com/utmapp/virglrenderer.git /src/virglrenderer \
    && git -C /src/virglrenderer checkout "$VIRGLRENDERER_REV" \
    && git -C /src/virglrenderer -c user.name='neptune-win11 build' \
         -c user.email='build@localhost' am /patches/virglrenderer/*.patch \
    && PKG_CONFIG_PATH=/opt/neptune/lib/pkgconfig \
       meson setup /build/virglrenderer /src/virglrenderer \
         --buildtype=release \
         --prefix=/opt/neptune \
         --libdir=lib \
         -Dvenus=true \
         -Dneptune=true \
         -Drender-server-worker=process \
         -Dcheck-gl-errors=false \
         -Dtests=false \
         -Dvtest=false \
    && meson compile -C /build/virglrenderer \
    && meson install -C /build/virglrenderer

ARG QEMU_REV=8ab298bc52158e52bbaf91b7f91b75d46d7384c9
COPY patches/qemu /patches/qemu
RUN git clone --filter=blob:none https://github.com/utmapp/qemu.git /src/qemu \
    && git -C /src/qemu checkout "$QEMU_REV" \
    && git -C /src/qemu -c user.name='neptune-win11 build' \
         -c user.email='build@localhost' am /patches/qemu/*.patch \
    && mkdir -p /build/qemu \
    && cd /build/qemu \
    && PKG_CONFIG_PATH=/opt/neptune/lib/pkgconfig \
       LDFLAGS=-Wl,-rpath,/opt/neptune/lib \
       /src/qemu/configure \
         --prefix=/opt/neptune \
         --target-list=x86_64-softmmu \
         --enable-kvm \
         --enable-spice \
         --enable-opengl \
         --enable-virglrenderer \
         --disable-werror \
         --disable-docs \
    && make -j"$(nproc)" \
    && make install

# Neptune probes the D3D12 loader once when QEMU starts. Build both the
# loader and its dynamically loaded core with the same native ABI as DXVK.
FROM build-base AS vkd3d
ARG VKD3D_REV=a8b7cd423d85ff2759a395fd12aae9f0bf123dcc
# Only Wine's standalone IDL compiler is needed.
RUN mkdir /tmp/widl \
    && pacman -Sywdd --noconfirm --cachedir /tmp/widl wine \
    && bsdtar -C / -xf /tmp/widl/wine-*.pkg.tar.zst usr/bin/widl \
    && rm -r /tmp/widl \
    && git init /src/vkd3d \
    && git -C /src/vkd3d fetch --depth=1 https://github.com/osy/vkd3d-proton.git "$VKD3D_REV" \
    && git -C /src/vkd3d checkout --detach FETCH_HEAD \
    && git -C /src/vkd3d submodule update --init --recursive --depth=1
COPY patches/vkd3d-linear-render-targets.patch /patches/
RUN git -C /src/vkd3d apply /patches/vkd3d-linear-render-targets.patch \
    && meson setup /build/vkd3d /src/vkd3d --buildtype=release --prefix=/opt/neptune --libdir=lib \
    && meson compile -j 10 -C /build/vkd3d \
    && meson install -C /build/vkd3d

FROM build-base AS guest-graphics
ARG MESA_REV=68b837cda82b83e4778f60dc40b471b0545ea9c3
ARG KIT_VERSION=10.0.26100.6584
RUN pacman -Syu --noconfirm --needed mingw-w64-gcc python-mako python-packaging python-ply python-yaml libisoburn \
    && mkdir -p /build/guest \
    && git init /src/mesa \
    && git -C /src/mesa fetch --depth=1 https://github.com/utmapp/mesa.git "$MESA_REV" \
    && git -C /src/mesa checkout --detach FETCH_HEAD
COPY patches/mesa-venus-mingw.patch /patches/
COPY tools/venus/build.sh /build/guest/
RUN git -C /src/mesa apply /patches/mesa-venus-mingw.patch \
    && bash /build/guest/build.sh

FROM docker.io/library/archlinux:base AS runtime

RUN pacman -Syu --noconfirm --needed \
      dosfstools \
      edk2-ovmf \
      glib2 \
      gnutls \
      libaio \
      libcap-ng \
      libdrm \
      libepoxy \
      libjpeg-turbo \
      libpng \
      libseccomp \
      libslirp \
      liburing \
      libusb \
      libx11 \
      libxcb \
      libxext \
      libxkbcommon \
      mesa \
      mtools \
      openssl \
      p7zip \
      pipewire \
      pixman \
      python \
      spice \
      swtpm \
      usbredir \
      virt-viewer \
      vulkan-icd-loader \
      vulkan-radeon \
      vulkan-tools \
      wimlib \
      zstd \
    && pacman -Scc --noconfirm

COPY --from=builder /opt/neptune /opt/neptune
COPY --from=vkd3d /opt/neptune/lib/libvkd3d-proton-d3d12*.so /opt/neptune/lib/
COPY --from=guest-graphics /build/guest/graphics.iso /opt/neptune/graphics.iso
COPY neptune_win11 /opt/neptune/app/neptune_win11
COPY unattended /opt/neptune/app/unattended

ENV PYTHONPATH=/opt/neptune/app \
    NPT_D3D11_LIBRARY_PATH=/opt/neptune/lib/libdxvk_d3d11.so \
    NPT_DXGI_LIBRARY_PATH=/opt/neptune/lib/libdxvk_dxgi.so \
    DXVK_WSI_DRIVER=Headless \
    LD_LIBRARY_PATH=/opt/neptune/lib

WORKDIR /var/lib/neptune
CMD ["python", "-m", "neptune_win11", "doctor"]
