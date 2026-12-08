#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
./Scripts/build-app.sh
INSTALL_PATH="$HOME/Applications/Luma.app"
BACKUP_DIR="$HOME/Library/Application Support/Luma/Backups"
mkdir -p "$HOME/Applications" "$BACKUP_DIR"
if [[ -d "$INSTALL_PATH" ]]; then
  rm -rf "$BACKUP_DIR/Luma-previous.app"
  ditto "$INSTALL_PATH" "$BACKUP_DIR/Luma-previous.app"
fi
if [[ -d "$HOME/Applications/Luma-previous.backup" ]]; then
  rm -rf "$BACKUP_DIR/Luma-previous.app"
  mv "$HOME/Applications/Luma-previous.backup" "$BACKUP_DIR/Luma-previous.app"
fi
ditto "$PWD/dist/Luma.app" "$INSTALL_PATH"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$INSTALL_PATH"
echo "Kuruldu: $INSTALL_PATH"

# Keep the former installation recoverable while keeping ~/Applications clean for Spotlight/LaunchServices.
setopt local_options null_glob
for legacy_backup in "$HOME/Applications"/Ceviri*.backup; do
  mv "$legacy_backup" "$BACKUP_DIR/"
done

LEGACY_PATH="$HOME/Applications/Ceviri.app"
if [[ -d "$LEGACY_PATH" ]]; then
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$LEGACY_PATH" || true
  mv "$LEGACY_PATH" "$BACKUP_DIR/Ceviri-renamed-$(date +%Y%m%d%H%M%S).backup"
fi
if [[ -d "$PWD/dist/Ceviri.app" ]]; then
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$PWD/dist/Ceviri.app" || true
  mv "$PWD/dist/Ceviri.app" "$BACKUP_DIR/Ceviri-dist-$(date +%Y%m%d%H%M%S).backup"
fi
