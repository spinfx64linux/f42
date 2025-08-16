#!/usr/bin/env bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Ensure script is run as root
if [ "$EUID" -ne 0 ]; then
  echo "Please run this script as root." >&2
  exit 1
fi

echo "Ensure /fx64 exists"
if [ ! -d /fx64 ]; then
  echo "Creating /fx64 directory..."
  mkdir -p /fx64 || { echo "Failed to create /fx64"; exit 1; }
  chmod -R 777 /fx64 || { echo "set /fx64 777"; exit 1; }
fi

echo "Copying all files and subdirectories from $SCRIPT_DIR to /fx64..."
cp -af "$SCRIPT_DIR"/. /fx64/ || { echo "Copy failed"; exit 1; } 
cd /fx64 || { echo "Cannot access /fx64"; exit 1; }

echo "Install RPM build tools"
dnf -y install rpm-build rpmdevtools
dnf -y install make gcc binutils

echo "Install tools"
dnf -y install p7zip p7zip-plugins

echo "Setup mock"
dnf -y install kernel-modules-$(uname -r)
dnf -y install mock

echo "Add current user to mock group"
usermod -a -G mock "${SUDO_USER:-$USER}"
echo "Added ${SUDO_USER:-$USER} to mock group (may require relogin to take effect)."

echo "Clean mock environment"
mock -r fedora-42-x86_64 --clean
rm -rf /var/tmp/*livemedia* /var/tmp/*tmp*livemedia* /var/lib/mock/*

echo "Building all RPMs from /fx64/build/SPECS..."
rm -rf "$HOME/rpmbuild"
mkdir -p "$HOME/rpmbuild"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS} >/dev/null 2>&1
cp -af /fx64/build/. "$HOME/rpmbuild/"

cd  "$HOME/rpmbuild/SPECS" || { echo "SPECS directory not found"; exit 1; }

for spec in *.spec; do
    if [ -f "$spec" ]; then
        echo "Building RPM for: $spec"
        rpmbuild -ba "$spec" || { echo "Failed to build $spec"; exit 1; }
    else
        echo "No .spec files found in ~rpmbuild/SPECS."
        break
    fi
done
#this rpm is installed as part of ?post
cd /fx64/

echo "install httpd & run createrepo"
dnf install -y httpd createrepo
cp $HOME/rpmbuild/RPMS/x86_64/*.rpm /var/www/html/
cd /var/www/html/
createrepo .
systemctl enable httpd
systemctl restart httpd
cd /fx64/

echo "Initialize and install required packages into chroot"
mock -r fedora-42-x86_64 --init
mock -r fedora-42-x86_64 --install lorax-lmc-novirt vim-minimal pykickstart livecd-tools

echo "Copy local content into chroot build directory"
mock -r fedora-42-x86_64 --copyin flat-fedora-live-cinnamon.ks /builddir/

echo "Temporarily disable SELinux (if enforcing)"
setenforce 0 2>/dev/null || echo "SELinux not enforcing or not available."

echo "Clean up previous lmc output"
mock -r fedora-42-x86_64 --enable-network --isolation=simple \
  --chroot "rm -rf /var/lmc /builddir/lmc-out"

echo "Run livemedia-creator build"
mock -r fedora-42-x86_64 --enable-network --isolation=simple \
  --chroot "cd /builddir && livemedia-creator \
    --ks flat-fedora-live-cinnamon.ks \
    --no-virt \
    --resultdir /builddir/lmc-out \
    --project fx64-f42 \
    --make-iso \
    --volid FX64_f42 \
    --iso-only \
    --iso-name fx64_f42_x86_64.iso \
    --releasever 42"




###
#<mock-chroot> livemedia-creator --ks flat-fedora-live-cinnamon.ks --no-virt --resultdir /var/lmc --project Fedora-Cinnamon-Live --make-iso --volid Fedora-Cinnamon-42 --iso-only --iso-name Fedora-Cinnamon-42-x86_64.iso --releasever 42
#<mock-chroot> livemedia-creator --ks flat-fedora-live-cinnamon.ks --no-virt --resultdir /var/lmc --project fx64-f42 --make-iso --volid FX64_f42 --iso-only --iso-name fx64_f42_x86_64.iso --releasever 42
