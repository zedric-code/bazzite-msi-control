# Allow build scripts to be referenced without being copied into the final image
FROM scratch AS ctx
COPY build_files /
COPY system_files /system_files

# Base Image
FROM ghcr.io/ublue-os/bazzite-nvidia-open@sha256:98a6a6a31670cbfa005866c6d6de2e768409dd7cb9db25f324b20cc55294fb89
## Other possible base images include:
# FROM ghcr.io/ublue-os/bazzite:testing
# FROM ghcr.io/ublue-os/aurora:stable
# FROM ghcr.io/ublue-os/bluefin-nvidia-open:stable
# 
# ... and so on, here are more base images
# Universal Blue Images: https://github.com/orgs/ublue-os/packages
# Fedora base image: quay.io/fedora/fedora-bootc:44
# CentOS base images: quay.io/centos-bootc/centos-bootc:stream10

### [IM]MUTABLE /opt
## Some bootable images, like Fedora, have /opt symlinked to /var/opt, in order to
## make it mutable/writable for users. However, some packages write files to this directory,
## thus its contents might be wiped out when bootc deploys an image, making it troublesome for
## some packages. Eg, google-chrome, docker-desktop.
##
## Uncomment the following line if one desires to make /opt immutable and be able to be used
## by the package manager.

# RUN rm /opt && mkdir /opt

### MODIFICATIONS
## make modifications desired in your image and install packages by modifying the build.sh script
## the following RUN directive does all the things required to run "build.sh" as recommended.

RUN --mount=type=bind,from=ctx,source=/,target=/ctx \
    --mount=type=secret,id=msi_ec_key,target=/run/secrets/msi-ec.key,required=true \
    --mount=type=secret,id=msi_ec_cert,target=/run/secrets/msi-ec.der,required=true \
    --mount=type=cache,dst=/var/cache \
    --mount=type=cache,dst=/var/log \
    --mount=type=tmpfs,dst=/tmp \
    /ctx/build.sh

### FINAL IMAGE VERIFICATION
## Verify the installed MSI-EC module and configuration in the final image.
RUN set -eu; \
    test -f /etc/depmod.d/msi-ec.conf; \
    test "$(cat /etc/depmod.d/msi-ec.conf)" = "override msi-ec * extra/msi-ec"; \
    KVER="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}' kernel-devel)"; \
    MODULE="/usr/lib/modules/$KVER/extra/msi-ec/msi-ec.ko"; \
    test -f "$MODULE"; \
    test "$(modinfo -F version "$MODULE")" = "0.18"; \
    test "$(modinfo -F signer "$MODULE")" = "MSI-EC CI Module Signing"; \
    test "$(modinfo -F sig_hashalgo "$MODULE")" = "sha256"; \
    VERMAGIC="$(modinfo -F vermagic "$MODULE")"; \
    case "$VERMAGIC" in "$KVER "*) ;; *) echo "ERROR: Incorrect module vermagic: $VERMAGIC"; exit 1 ;; esac; \
FOUND_MODULE="$(modinfo -k "$KVER" -n msi-ec)"; \
test "$(readlink -f "$FOUND_MODULE")" = "$(readlink -f "$MODULE")"; \
    echo "FINAL IMAGE VERIFICATION PASSED"; \
    echo "Kernel: $KVER"; \
    echo "Module: $MODULE"; \
    echo "Version: 0.18"; \
    echo "Signer: MSI-EC CI Module Signing"; \
    echo "Signature: SHA256"; \
    echo "Vermagic: $VERMAGIC"

### LINTING
## Verify final image and contents are correct.
RUN bootc container lint
