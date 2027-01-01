#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLUTTER_DIR="$ROOT_DIR/flutter"
BUNDLE_DIR="$FLUTTER_DIR/build/linux/x64/release/bundle"
OUT_DIR="$ROOT_DIR/dist"
VERSION="${ARTOO_VERSION:-0.1.0}"

mkdir -p "$OUT_DIR"

echo "==> Building Artoo Linux release bundle (v$VERSION)…"
(cd "$FLUTTER_DIR" && flutter build linux --release)

echo "==> Stripping libartoo_ffi.so if present…"
if [[ -f "$BUNDLE_DIR/lib/libartoo_ffi.so" ]] && command -v strip >/dev/null 2>&1; then
  strip --strip-unneeded "$BUNDLE_DIR/lib/libartoo_ffi.so" || true
fi

if command -v dpkg-deb >/dev/null 2>&1; then
  echo "==> Packaging .deb…"
  DEB_TMP="$(mktemp -d)"
  DEB_STAGE="$DEB_TMP/artoo_${VERSION}_amd64"
  mkdir -p "$DEB_STAGE/DEBIAN" \
           "$DEB_STAGE/opt/artoo" \
           "$DEB_STAGE/usr/local/bin" \
           "$DEB_STAGE/usr/share/applications" \
           "$DEB_STAGE/usr/share/metainfo"
  chmod 0755 "$DEB_STAGE/DEBIAN"

  cp -a "$BUNDLE_DIR/." "$DEB_STAGE/opt/artoo/"
  cat > "$DEB_STAGE/usr/local/bin/artoo" <<'EOF'
#!/usr/bin/env bash
exec /opt/artoo/artoo "$@"
EOF
  chmod 0755 "$DEB_STAGE/usr/local/bin/artoo"

  cat > "$DEB_STAGE/usr/share/applications/in.hanudash.artoo.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Artoo
Comment=Local-first AI chat and coding agent workbench
Exec=/usr/local/bin/artoo
Terminal=false
Categories=Development;
EOF

  RELEASE_DATE="$(date +%Y-%m-%d)"
  cat > "$DEB_STAGE/usr/share/metainfo/in.hanudash.artoo.metainfo.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<component type="desktop-application">
  <id>in.hanudash.artoo</id>
  <name>Artoo</name>
  <summary>Local-first AI chat and coding agent workbench</summary>
  <developer id="in.hanudash">
    <name>Hanudash.in</name>
  </developer>
  <metadata_license>CC0-1.0</metadata_license>
  <project_license>MIT</project_license>
  <content_rating type="oars-1.1"/>
  <description>
    <p>
      A local-first Flutter + Rust AI chat and coding-agent desktop app with
      SQLite FTS5 memory, context budgeting, MCP tool support, and an animated
      robot-head avatar. Defaults to openrouter/free and supports local servers
      like Ollama and LM Studio.
    </p>
  </description>
  <launchable type="desktop-id">in.hanudash.artoo.desktop</launchable>
  <url type="homepage">https://hanudash.in</url>
  <url type="vcs-browser">https://github.com/arunlive28/Artoo</url>
  <releases>
    <release version="$VERSION" date="$RELEASE_DATE"/>
  </releases>
</component>
EOF

  cat > "$DEB_STAGE/DEBIAN/control" <<EOF
Package: artoo
Version: $VERSION
Section: utils
Priority: optional
Architecture: amd64
Maintainer: Hanudash.in <hello@hanudash.in>
Homepage: https://hanudash.in
Description: Local-first Flutter + Rust AI chat and coding agent workbench.
EOF

  dpkg-deb --build --root-owner-group "$DEB_STAGE" "$OUT_DIR/artoo_${VERSION}_amd64.deb"
  rm -rf "$DEB_TMP"
  echo "✓ Built $OUT_DIR/artoo_${VERSION}_amd64.deb"
else
  echo "Skipping .deb (dpkg-deb not found)."
fi

APPIMAGETOOL=""
if command -v appimagetool >/dev/null 2>&1; then
  APPIMAGETOOL="appimagetool"
elif [[ -x "$HOME/.local/bin/appimagetool" ]]; then
  APPIMAGETOOL="$HOME/.local/bin/appimagetool"
fi

if [[ -n "$APPIMAGETOOL" ]]; then
  echo "==> Packaging .AppImage…"
  APPIMAGE_TMP="$(mktemp -d)"
  APPDIR="$APPIMAGE_TMP/Artoo.AppDir"
  mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/share/applications" "$APPDIR/usr/share/icons/hicolor/scalable/apps" "$APPDIR/usr/share/metainfo"
  cp -a "$BUNDLE_DIR/." "$APPDIR/usr/bin/"
  cat > "$APPDIR/AppRun" <<'EOF'
#!/usr/bin/env bash
HERE="$(dirname "$(readlink -f "$0")")"
exec "$HERE/usr/bin/artoo" "$@"
EOF
  chmod 0755 "$APPDIR/AppRun"
  cat > "$APPDIR/artoo.svg" <<'EOF'
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128">
  <rect x="14" y="28" width="100" height="74" rx="22" fill="#23293a" stroke="#64b5f6" stroke-width="5"/>
  <rect x="26" y="42" width="76" height="46" rx="14" fill="#101521"/>
  <circle cx="48" cy="65" r="10" fill="#4dd0e1"/>
  <circle cx="80" cy="65" r="10" fill="#4dd0e1"/>
  <line x1="64" y1="28" x2="64" y2="14" stroke="#64b5f6" stroke-width="5" stroke-linecap="round"/>
  <circle cx="64" cy="11" r="6" fill="#ff8a65"/>
</svg>
EOF
  cp "$APPDIR/artoo.svg" "$APPDIR/usr/share/icons/hicolor/scalable/apps/artoo.svg"
  if command -v rsvg-convert >/dev/null 2>&1; then
    rsvg-convert -w 256 -h 256 "$APPDIR/artoo.svg" -o "$APPDIR/artoo.png"
    cp "$APPDIR/artoo.png" "$APPDIR/.DirIcon"
  fi
  cat > "$APPDIR/in.hanudash.artoo.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Artoo
Comment=Local-first AI chat and coding agent workbench
Exec=artoo
Icon=artoo
Terminal=false
Categories=Development;
EOF
  cp "$APPDIR/in.hanudash.artoo.desktop" "$APPDIR/usr/share/applications/in.hanudash.artoo.desktop"
  RELEASE_DATE="$(date +%Y-%m-%d)"
  cat > "$APPDIR/usr/share/metainfo/in.hanudash.artoo.appdata.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<component type="desktop-application">
  <id>in.hanudash.artoo</id>
  <name>Artoo</name>
  <summary>Local-first AI chat and coding agent workbench</summary>
  <developer id="in.hanudash">
    <name>Hanudash.in</name>
  </developer>
  <metadata_license>CC0-1.0</metadata_license>
  <project_license>MIT</project_license>
  <content_rating type="oars-1.1"/>
  <description>
    <p>
      A local-first Flutter + Rust AI chat and coding-agent desktop app with
      SQLite FTS5 memory, context budgeting, MCP tool support, and an animated
      robot-head avatar. Defaults to openrouter/free and supports local servers
      like Ollama and LM Studio.
    </p>
  </description>
  <launchable type="desktop-id">in.hanudash.artoo.desktop</launchable>
  <url type="homepage">https://hanudash.in</url>
  <url type="vcs-browser">https://github.com/arunlive28/Artoo</url>
  <releases>
    <release version="$VERSION" date="$RELEASE_DATE"/>
  </releases>
</component>
EOF
  APPIMAGE_OUT="$OUT_DIR/Artoo-${VERSION}-x86_64.AppImage"
  APPIMAGE_STAGE_OUT="$OUT_DIR/.Artoo-${VERSION}-x86_64.AppImage.tmp"
  rm -f "$APPIMAGE_STAGE_OUT"
  ARCH=x86_64 "$APPIMAGETOOL" "$APPDIR" "$APPIMAGE_STAGE_OUT"
  mv -f "$APPIMAGE_STAGE_OUT" "$APPIMAGE_OUT"
  rm -rf "$APPIMAGE_TMP"
  echo "✓ Built $APPIMAGE_OUT"
else
  echo "Skipping .AppImage (appimagetool not found; install from https://github.com/AppImage/appimagetool)."
fi

echo "==> Packaging complete. Artifacts in $OUT_DIR"
