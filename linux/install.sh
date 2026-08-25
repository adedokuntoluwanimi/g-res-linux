#!/bin/sh
set -eu

APP_NAME="G-RES"
APP_ID="com.terracodeanalytics.gres"
APP_URL="https://resistivity.terracodeanalytics.com"
INSTALL_URL="$APP_URL/install/linux.sh"
RELEASE_BASE="https://github.com/adedokuntoluwanimi/g-res-linux/releases/latest/download"
PUBLIC_KEY_URL="https://raw.githubusercontent.com/adedokuntoluwanimi/g-res-linux/main/site/gpg.key"
BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
LIB_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/g-res"
APPLICATION_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
ICON_ROOT="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/g-res"
CLI_PATH="$BIN_DIR/g-res"
MODE_FILE="$LIB_DIR/install-mode"
APPIMAGE_PATH="$LIB_DIR/G-RES.AppImage"
DESKTOP_PATH="$APPLICATION_DIR/$APP_ID.desktop"

say() { printf '%s\n' "$*"; }
fail() { printf 'G-RES: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

architecture() {
  case "$(uname -m 2>/dev/null || true)" in
    x86_64|amd64) printf 'x86_64' ;;
    aarch64|arm64) printf 'arm64' ;;
    *) fail "This release supports x86_64 and ARM64 Linux only." ;;
  esac
}

browser_command() {
  for candidate in google-chrome-stable google-chrome chromium chromium-browser microsoft-edge-stable microsoft-edge brave-browser brave; do
    if have "$candidate"; then printf '%s' "$candidate"; return 0; fi
  done
  return 1
}

refresh_desktop() {
  have update-desktop-database && update-desktop-database "$APPLICATION_DIR" >/dev/null 2>&1 || true
  have gtk-update-icon-cache && gtk-update-icon-cache -f -t "${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor" >/dev/null 2>&1 || true
}

install_icon() {
  size="$1"
  target_dir="$ICON_ROOT/${size}x${size}/apps"
  mkdir -p "$target_dir"
  curl -fsSL "$APP_URL/icons/icon-${size}.png" -o "$target_dir/$APP_ID.png" || fail "Could not download the G-RES icon. Check your connection and try again."
}

write_desktop_entry() {
  mkdir -p "$APPLICATION_DIR"
  cat >"$DESKTOP_PATH" <<EOF
[Desktop Entry]
Type=Application
Name=G-RES
Comment=Electrical resistivity processing and reporting
Exec=$CLI_PATH launch %U
Icon=$APP_ID
Terminal=false
Categories=Science;Education;Utility;
StartupNotify=true
StartupWMClass=G-RES
MimeType=x-scheme-handler/gres;
EOF
  chmod 0644 "$DESKTOP_PATH"
}

install_self() {
  mkdir -p "$BIN_DIR" "$LIB_DIR"
  curl -fsSL "$INSTALL_URL" -o "$CLI_PATH" || fail "Could not download the G-RES command. Check your connection and try again."
  chmod 0755 "$CLI_PATH"
}

verify_bundle() {
  work_dir="$1"
  asset="$2"
  have sha256sum || fail "sha256sum is required to verify the G-RES download."
  have gpg || fail "GnuPG is required to verify the signed G-RES download. Install gpg and try again."
  curl -fsSL "$RELEASE_BASE/SHA256SUMS" -o "$work_dir/SHA256SUMS" || fail "Signed release checksums are unavailable."
  curl -fsSL "$RELEASE_BASE/SHA256SUMS.asc" -o "$work_dir/SHA256SUMS.asc" || fail "The release signature is unavailable."
  curl -fsSL "$PUBLIC_KEY_URL" -o "$work_dir/gpg.key" || fail "The G-RES release signing key is unavailable."
  verify_home="$work_dir/gnupg"
  mkdir -m 0700 "$verify_home"
  GNUPGHOME="$verify_home" gpg --quiet --import "$work_dir/gpg.key" >/dev/null 2>&1 || fail "The G-RES signing key could not be imported."
  GNUPGHOME="$verify_home" gpg --quiet --verify "$work_dir/SHA256SUMS.asc" "$work_dir/SHA256SUMS" >/dev/null 2>&1 || fail "The G-RES release signature is invalid. Nothing was installed."
  expected="$(awk -v name="$asset" '$2 == name || $2 == "*" name { print $1; exit }' "$work_dir/SHA256SUMS")"
  [ -n "$expected" ] || fail "The signed checksums do not contain this G-RES build."
  actual="$(sha256sum "$work_dir/$asset" | awk '{print $1}')"
  [ "$actual" = "$expected" ] || fail "The G-RES download checksum does not match. Nothing was installed."
}

install_browser() {
  browser="$(browser_command || true)"
  [ -n "$browser" ] || fail "Chrome, Chromium, Edge, or Brave is required for the browser-backed edition. Use --bundled if no supported browser is installed."
  install_self
  install_icon 192
  install_icon 512
  printf 'browser\n' >"$MODE_FILE"
  printf '%s\n' "$browser" >"$LIB_DIR/browser-command"
  write_desktop_entry
  refresh_desktop
  say "$APP_NAME is installed. Launch it from your application menu or run: g-res"
  case ":$PATH:" in *":$BIN_DIR:"*) ;; *) say "Add $BIN_DIR to PATH if the g-res command is not found in a new terminal." ;; esac
}

install_bundled() {
  arch="$(architecture)"
  asset="G-RES-linux-$arch.AppImage"
  have curl || fail "curl is required to install G-RES."
  work_dir="$(mktemp -d)"
  trap 'rm -rf "$work_dir"' EXIT HUP INT TERM
  say "Downloading the signed $arch G-RES desktop application…"
  curl -fL "$RELEASE_BASE/$asset" -o "$work_dir/$asset" || fail "The bundled G-RES release is not available for $arch."
  verify_bundle "$work_dir" "$asset"
  install_self
  mkdir -p "$LIB_DIR"
  cp "$work_dir/$asset" "$APPIMAGE_PATH"
  chmod 0755 "$APPIMAGE_PATH"
  install_icon 192
  install_icon 512
  printf 'bundled\n' >"$MODE_FILE"
  write_desktop_entry
  refresh_desktop
  say "$APP_NAME bundled edition is installed. Launch it from your application menu or run: g-res"
}

launch_app() {
  mode="$(cat "$MODE_FILE" 2>/dev/null || printf 'browser')"
  if [ "$mode" = "bundled" ] && [ -x "$APPIMAGE_PATH" ]; then
    exec "$APPIMAGE_PATH" "$@"
  fi
  browser="$(cat "$LIB_DIR/browser-command" 2>/dev/null || true)"
  [ -n "$browser" ] && have "$browser" || browser="$(browser_command || true)"
  [ -n "$browser" ] || fail "No supported Chromium browser was found. Run the bundled installer or install Chrome, Chromium, Edge, or Brave."
  mkdir -p "$CONFIG_DIR/browser"
  exec "$browser" --app="$APP_URL" --class="G-RES" --user-data-dir="$CONFIG_DIR/browser" "$@"
}

doctor() {
  say "G-RES Linux diagnostics"
  say "Architecture: $(architecture)"
  say "Install mode: $(cat "$MODE_FILE" 2>/dev/null || printf 'not installed')"
  say "CLI: $([ -x "$CLI_PATH" ] && printf 'ok' || printf 'missing')"
  say "Desktop entry: $([ -f "$DESKTOP_PATH" ] && printf 'ok' || printf 'missing')"
  say "Desktop session: ${XDG_CURRENT_DESKTOP:-unknown} (${XDG_SESSION_TYPE:-unknown})"
  browser="$(browser_command || true)"
  say "Chromium browser: ${browser:-not found}"
  if [ -x "$APPIMAGE_PATH" ]; then say "Bundled AppImage: ok"; else say "Bundled AppImage: not installed"; fi
  if curl -fsS "$APP_URL/readyz" >/dev/null 2>&1; then say "G-RES service: reachable"; else say "G-RES service: unavailable"; return 1; fi
}

uninstall_app() {
  purge="${1:-}"
  rm -f "$DESKTOP_PATH" "$APPIMAGE_PATH" "$MODE_FILE" "$LIB_DIR/browser-command"
  rm -f "$ICON_ROOT/192x192/apps/$APP_ID.png" "$ICON_ROOT/512x512/apps/$APP_ID.png"
  if [ "$purge" = "--purge" ]; then
    [ -n "$CONFIG_DIR" ] && [ "$CONFIG_DIR" != "/" ] && rm -rf "$CONFIG_DIR"
    [ -n "$LIB_DIR" ] && [ "$LIB_DIR" != "/" ] && rm -rf "$LIB_DIR"
    say "G-RES and its Linux profile data were removed."
  else
    say "G-RES was removed. Profile data was preserved; use g-res uninstall --purge before removing the command if you want to delete it."
  fi
  refresh_desktop
  rm -f "$CLI_PATH"
}

update_app() {
  mode="$(cat "$MODE_FILE" 2>/dev/null || printf 'browser')"
  if [ "$mode" = "bundled" ]; then install_bundled; else install_browser; fi
}

usage() {
  cat <<'EOF'
G-RES Linux
  g-res                       Launch G-RES
  g-res doctor                Check the installation
  g-res update                Update the launcher or bundled app
  g-res uninstall [--purge]   Remove G-RES

Installer options
  --browser                   Install the browser-backed edition
  --bundled                   Install the bundled Electron edition
EOF
}

command_name="$(basename "$0")"
case "${1:-}" in
  --bundled) install_bundled ;;
  --browser) install_browser ;;
  launch) shift; launch_app "$@" ;;
  doctor) doctor ;;
  update) update_app ;;
  uninstall) shift; uninstall_app "${1:-}" ;;
  --help|-h|help) usage ;;
  "") if [ "$command_name" = "g-res" ]; then launch_app; else install_browser; fi ;;
  *) fail "Unknown command. Run g-res --help." ;;
esac
