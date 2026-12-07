#!/bin/sh
# Packages one of the native apps (Files or Settings) as an AppRuntime app
# bundle of format version 1, the format for plain Linux programs:
#
#   https://github.com/PureSwift/AppRuntime/blob/master/Documentation/BundleFormat.md
#
#   <id>.app/
#   ├── manifest.json
#   ├── bin/<arch>/<executable>
#   ├── resources/            the app's files, when it has any
#   └── run.sh                starts the program with no sandbox around it
#
# These apps talk to the session and system buses and open the user's files,
# which AppRuntime's sandbox doesn't allow, so run.sh (or the installed
# program) starts them, and their manifests ask for a display and nothing else.
# The bundle holds only the program: Swift's runtime, Cacao and SDL3 are the
# image's.
#
# Usage:
#   Scripts/native-bundle.sh <files|settings> [--arch ARCH] [--out DIR]
#       [--binary FILE] [--squashfs]
#
# Without --binary it builds the program with `swift build --traits Native`.
# --squashfs also writes <id>.app.squashfs, as the format's §7.1 has it.
set -eu

app=${1:-}
[ -n "$app" ] || { sed -n '/^# Usage:/,/^set -eu/p' "$0" | sed '$d;s/^# \{0,1\}//' >&2; exit 2; }
shift

case "$app" in
files)
  id=org.pureswift.files name=Files executable=files
  description="Browse, search and manage files and folders"
  capabilities='"Display"' ;;
settings)
  id=org.pureswift.settings name=Settings executable=settings
  description="Appearance, Wi-Fi, Bluetooth and power"
  capabilities='"Display"' ;;
*) echo "unknown app: $app (files or settings)" >&2; exit 2 ;;
esac

arch= out= binary= squashfs=0
while [ $# -gt 0 ]; do
  case "$1" in
  --arch) arch=$2; shift 2 ;;
  --out) out=$2; shift 2 ;;
  --binary) binary=$2; shift 2 ;;
  --squashfs) squashfs=1; shift ;;
  *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

if [ -z "$arch" ]; then
  case "$(uname -m)" in
  aarch64|arm64) arch=arm64 ;;
  x86_64|amd64) arch=x86_64 ;;
  i?86) arch=i386 ;;
  armv7*) arch=armv7 ;;
  armv6*) arch=armv6 ;;
  armv5*) arch=armv5 ;;
  *) echo "unsupported architecture: $(uname -m)" >&2; exit 1 ;;
  esac
fi

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
out=${out:-$root/.build/bundles}
version=$(sed -n 's/^ *version: *"\([^"]*\)".*/\1/p' "$root/Manifests/$name/App.swift" 2>/dev/null | head -1)
version=${version:-0.1}
build=$(git -C "$root" rev-list --count HEAD 2>/dev/null || echo 1)

if [ -z "$binary" ]; then
  (cd "$root" && swift build -c release --traits Native --product "$executable")
  binary=$(cd "$root" && swift build -c release --traits Native --show-bin-path)/$executable
fi
[ -x "$binary" ] || { echo "no program at $binary" >&2; exit 1; }

bundle=$out/$id.app
rm -rf "$bundle"
mkdir -p "$bundle/bin/$arch"
install -m 0755 "$binary" "$bundle/bin/$arch/$executable"
[ -d "$root/Resources/$name" ] && { mkdir -p "$bundle/resources"; cp -R "$root/Resources/$name/." "$bundle/resources/"; }

cat > "$bundle/manifest.json" <<EOF
{
  "architectures" : [ "$arch" ],
  "build" : "$build",
  "capabilities" : [ $capabilities ],
  "description" : "$description",
  "executable" : "$executable",
  "formatVersion" : 1,
  "id" : "$id",
  "name" : "$name",
  "sdk" : "1.0",
  "version" : "$version"
}
EOF

# §6.3: selects the architecture, sets the working directory to the bundle
# root and runs the program; the Swift runtime and Cacao come from the OS.
cat > "$bundle/run.sh" <<'EOF'
#!/bin/sh
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
case "$(uname -m)" in
aarch64|arm64) arch=arm64 ;;
x86_64|amd64) arch=x86_64 ;;
i?86) arch=i386 ;;
armv7*) arch=armv7 ;;
armv6*) arch=armv6 ;;
armv5*) arch=armv5 ;;
*) echo "unsupported architecture: $(uname -m)" >&2; exit 1 ;;
esac
exe=$(sed -n 's/.*"executable" *: *"\([^"]*\)".*/\1/p' "$here/manifest.json")
bin=$here/bin/$arch/$exe
[ -x "$bin" ] || { echo "no $exe for $arch in this bundle" >&2; exit 1; }
[ -d "$here/lib/$arch" ] && export LD_LIBRARY_PATH=$here/lib/$arch${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}
export BUNDLE_PATH=$here
cd "$here"
exec "$bin" "$@"
EOF
chmod 0755 "$bundle/run.sh"

# §3.2: the manifest names a program that is there, for every architecture.
[ -x "$bundle/bin/$arch/$executable" ] && [ -s "$bundle/manifest.json" ]

if [ "$squashfs" = 1 ]; then
  rm -f "$bundle.squashfs"
  mksquashfs "$bundle" "$bundle.squashfs" -comp zstd -all-root -noappend >/dev/null
  echo "$bundle.squashfs"
fi
echo "$bundle"
