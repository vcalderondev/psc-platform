#!/bin/sh
# Build a self-contained Debian bookworm AArch64 Wi-Fi/Bluetooth tools package.
set -eu

HERE="$(CDPATH= cd -- "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
OUT="${AARCH64_NET_OUT:-$REPO/out/aarch64-net}"
IMAGE="${PSC_SIM_IMAGE:-psc-sim}"
mkdir -p "$OUT"
docker image inspect "$IMAGE" >/dev/null 2>&1 || { echo "missing ARM64 image: $IMAGE" >&2; exit 2; }

docker run --rm -i --network bridge -v "$OUT:/out" "$IMAGE" sh -s <<'INSIDE'
set -eu
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/tmp/apt.log 2>&1
apt-get install -y -qq --no-install-recommends \
    'wpasupplicant=2:2.10-12+deb12u3' 'iw=5.19-1' \
    'bluez=5.66-1+deb12u3' 'bluez-alsa-utils=4.0.0-2' \
    'busybox-static=1:1.35.0-4+deb12u1+b1' 'dbus=1.14.10-1~deb12u2' \
    'rfkill=2.38.1-5+deb12u4' curl ca-certificates make gcc libssl-dev \
    libnl-3-dev libnl-genl-3-dev libnl-route-3-dev >>/tmp/apt.log 2>&1

# Debian does not package wpa_passphrase. Build that one utility from the
# pinned upstream 2.12 release while keeping the distribution's wpa_supplicant.
WPA=2.12
WPA_SHA=08e23937e16d0155e55cab2b51f51fbe10d80a1aa91c4e15442645059b737ef6
curl -LfsS --retry 2 -o /tmp/wpa.tar.gz "https://w1.fi/releases/wpa_supplicant-$WPA.tar.gz"
echo "$WPA_SHA  /tmp/wpa.tar.gz" | sha256sum -c - >/dev/null
rm -rf /tmp/wpa
mkdir /tmp/wpa
tar xzf /tmp/wpa.tar.gz -C /tmp/wpa --strip-components=1
cp /tmp/wpa/wpa_supplicant/defconfig /tmp/wpa/wpa_supplicant/.config
if ! make -C /tmp/wpa/wpa_supplicant wpa_passphrase >/tmp/wpa-build.log 2>&1; then
    cat /tmp/wpa-build.log
    exit 1
fi

STAGE=/out/rootfs
rm -rf "$STAGE" /out/psc-net-aarch64.tar.gz
mkdir -p "$STAGE/usr/sbin" "$STAGE/usr/bin" "$STAGE/usr/libexec/bluetooth" \
    "$STAGE/usr/lib/aarch64-linux-gnu" "$STAGE/usr/lib/aarch64-net" \
    "$STAGE/usr/share/doc/aarch64-net"

install -m 755 /usr/sbin/wpa_supplicant /usr/sbin/wpa_cli "$STAGE/usr/sbin/"
install -m 755 /tmp/wpa/wpa_supplicant/wpa_passphrase "$STAGE/usr/sbin/"
install -m 755 /usr/sbin/iw /usr/sbin/rfkill "$STAGE/usr/sbin/"
install -m 755 /usr/libexec/bluetooth/bluetoothd "$STAGE/usr/libexec/bluetooth/"
install -m 755 /usr/bin/bluetoothctl /usr/bin/btmgmt /usr/bin/bluealsa /usr/bin/dbus-daemon "$STAGE/usr/bin/"
install -m 755 /bin/busybox "$STAGE/usr/lib/aarch64-net/busybox"
ln -s bluealsa "$STAGE/usr/bin/bluealsad"

# D-Bus service policy, BlueZ defaults and ALSA configuration needed by bluealsa.
mkdir -p "$STAGE/usr/share/dbus-1/system-services" "$STAGE/usr/share/alsa" \
    "$STAGE/etc/alsa/conf.d" "$STAGE/etc/bluetooth" "$STAGE/etc/dbus-1/system.d"
cp -a /usr/share/dbus-1/system.conf "$STAGE/usr/share/dbus-1/"
cp -a /etc/dbus-1/system.d/. "$STAGE/etc/dbus-1/system.d/"
cp -a /usr/share/dbus-1/system-services/. "$STAGE/usr/share/dbus-1/system-services/" 2>/dev/null || :
cp -a /usr/share/alsa/. "$STAGE/usr/share/alsa/"
cp -a /etc/alsa/conf.d/. "$STAGE/etc/alsa/conf.d/"
cp -a /etc/bluetooth/main.conf "$STAGE/etc/bluetooth/"
cp -a /usr/lib/aarch64-linux-gnu/alsa-lib "$STAGE/usr/lib/aarch64-linux-gnu/" 2>/dev/null || :

# Collect the non-glibc runtime closure of every ELF, including ALSA plugins.
ELFS="$STAGE/usr/sbin/wpa_supplicant $STAGE/usr/sbin/wpa_cli $STAGE/usr/sbin/wpa_passphrase $STAGE/usr/sbin/iw $STAGE/usr/sbin/rfkill $STAGE/usr/libexec/bluetooth/bluetoothd $STAGE/usr/bin/bluetoothctl $STAGE/usr/bin/btmgmt $STAGE/usr/bin/bluealsa $STAGE/usr/bin/dbus-daemon"
for so in "$STAGE"/usr/lib/aarch64-linux-gnu/alsa-lib/*.so; do [ -f "$so" ] && ELFS="$ELFS $so"; done
for elf in $ELFS; do
    ldd "$elf" 2>/dev/null | sed -n 's/.*=> \(\/[^ ]*\).*/\1/p; s/^[[:space:]]*\(\/[^ ]*\).*/\1/p'
done | sort -u | while read -r lib; do
    [ -f "$lib" ] || continue
    base=${lib##*/}
    case "$base" in
        libc.so.6|ld-linux-aarch64.so.1|libm.so.6|libpthread.so.0|libdl.so.2|librt.so.1|libresolv.so.2) continue ;;
    esac
    cp -L "$lib" "$STAGE/usr/lib/aarch64-linux-gnu/$base"
done

for p in wpasupplicant iw bluez bluez-alsa-utils busybox-static dbus rfkill; do
    [ -f "/usr/share/doc/$p/copyright" ] && cp "/usr/share/doc/$p/copyright" "$STAGE/usr/share/doc/aarch64-net/$p.copyright"
    echo "$p=$(dpkg-query -W -f='${Version}' "$p")"
done > "$STAGE/usr/lib/aarch64-net/VERSIONS"
echo "wpa_passphrase=$WPA" >> "$STAGE/usr/lib/aarch64-net/VERSIONS"

export LD_LIBRARY_PATH="$STAGE/usr/lib/aarch64-linux-gnu"
for b in "$STAGE/usr/sbin/wpa_supplicant" "$STAGE/usr/sbin/wpa_cli" "$STAGE/usr/sbin/wpa_passphrase" \
         "$STAGE/usr/sbin/iw" "$STAGE/usr/sbin/rfkill" "$STAGE/usr/libexec/bluetooth/bluetoothd" \
         "$STAGE/usr/bin/bluetoothctl" "$STAGE/usr/bin/btmgmt" "$STAGE/usr/bin/bluealsa" "$STAGE/usr/bin/dbus-daemon"; do
    if ldd "$b" 2>/dev/null | grep -q 'not found'; then echo "unresolved dependency: $b"; ldd "$b"; exit 1; fi
done
"$STAGE/usr/sbin/wpa_supplicant" -v 2>&1 | grep -q '^wpa_supplicant v'
"$STAGE/usr/sbin/iw" --version | grep -q '^iw version'
"$STAGE/usr/libexec/bluetooth/bluetoothd" --version | grep -q '^5\.'
"$STAGE/usr/bin/btmgmt" --version | grep -q '^btmgmt'
"$STAGE/usr/bin/bluealsa" --version 2>&1 | grep -q '^v[0-9]'
"$STAGE/usr/bin/dbus-daemon" --version | grep -q '^D-Bus Message Bus Daemon'
"$STAGE/usr/lib/aarch64-net/busybox" | grep -q '^BusyBox v'
"$STAGE/usr/sbin/wpa_passphrase" test-ssid test-passphrase | grep -q 'psk=[0-9a-f]\{64\}'

for f in $(find "$STAGE" -type f); do
    if [ "$(head -c4 "$f" | od -An -tx1 | tr -d ' \n')" = 7f454c46 ]; then
        readelf -h "$f" | grep -q 'Machine:.*AArch64' || { echo "non-AArch64 ELF: $f"; exit 1; }
    fi
done
tar czf /out/psc-net-aarch64.tar.gz -C "$STAGE" etc usr
cp "$STAGE/usr/lib/aarch64-net/VERSIONS" /out/VERSIONS
find "$STAGE" -type f -o -type l | sed "s#^$STAGE/##" | sort > /out/FILES
ls -lh /out/psc-net-aarch64.tar.gz
INSIDE

echo "AArch64 network/Bluetooth package: $OUT/psc-net-aarch64.tar.gz"
