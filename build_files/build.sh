#!/bin/bash
set -euo pipefail

# Copy custom system files into the image.
cp -avf "/ctx/system_files"/. /

# Identify the kernel version supplied by the base image.
KVER="$(rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH}' kernel-devel)"

echo "Building MSI-EC for kernel: $KVER"

# Verify the matching kernel build environment.
test -d "/usr/lib/modules/$KVER"
test -d "/usr/src/kernels/$KVER"
test -x "/usr/src/kernels/$KVER/scripts/sign-file"

# Verify the signing inputs.
test -r /run/secrets/msi-ec.key
test -r /run/secrets/msi-ec.der

# Extract and compile MSI-EC.
mkdir -p /tmp/msi-ec-build
tar -xzf /ctx/msi-ec-0.18.tar.gz -C /tmp/msi-ec-build
cd /tmp/msi-ec-build/msi-ec-0.18

make KERNELRELEASE="$KVER"

# Sign the module using the CI signing key.
"/usr/src/kernels/$KVER/scripts/sign-file" sha256 \
    /run/secrets/msi-ec.key \
    /run/secrets/msi-ec.der \
    msi-ec.ko

# Verify the module signature and kernel compatibility.
SIGNER="$(modinfo -F signer msi-ec.ko)"
VERMAGIC="$(modinfo -F vermagic msi-ec.ko)"
HASHALGO="$(modinfo -F sig_hashalgo msi-ec.ko)"

test "$SIGNER" = "MSI-EC CI Module Signing"
test "$HASHALGO" = "sha256"

case "$VERMAGIC" in
    "$KVER "*) ;;
    *)
        echo "ERROR: Module kernel version does not match $KVER"
        exit 1
        ;;
esac

echo "MSI-EC module verification:"
echo "  Kernel:    $KVER"
echo "  Signer:    $SIGNER"
echo "  Hash:      $HASHALGO"
echo "  Vermagic:  $VERMAGIC"

# Install the signed module into the image.
install -D -m 0644 msi-ec.ko \
    "/usr/lib/modules/$KVER/extra/msi-ec/msi-ec.ko"

# Register MSI-EC for loading during boot.
install -D -m 0644 /dev/null \
    /usr/lib/modules-load.d/msi-ec.conf
printf '%s\n' 'msi-ec' > /usr/lib/modules-load.d/msi-ec.conf

# Regenerate the kernel module dependency indexes.
depmod -a "$KVER"

# Verify that the installed module can be discovered.
test "$(modinfo -k "$KVER" -F signer msi-ec)" = \
    "MSI-EC CI Module Signing"

modprobe --set-version "$KVER" --show-depends msi-ec

echo "SUCCESS: MSI-EC v0.18 compiled, signed and installed for $KVER"
