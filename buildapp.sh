#!/usr/bin/env bash
set -euo pipefail

APP_NAME="FastCalc"
EXECUTABLE_NAME="fastcalc"
BUNDLE_NAME="${APP_NAME}.app"
ZIP_NAME="${APP_NAME}-macOS-universal.zip"
ICON_FILE_NAME="fastcalc.icns"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
BUILD_ARM_DIR="${ROOT_DIR}/.build-arm64"
BUILD_X86_DIR="${ROOT_DIR}/.build-x86_64"
APP_DIR="${DIST_DIR}/${BUNDLE_NAME}"
BINARY_PATH="${APP_DIR}/Contents/MacOS/${EXECUTABLE_NAME}"
PLIST_PATH="${APP_DIR}/Contents/Info.plist"
ZIP_PATH="${DIST_DIR}/${ZIP_NAME}"
ICON_SOURCE_PATH="${ROOT_DIR}/resources/${ICON_FILE_NAME}"
ICON_BUNDLE_PATH="${APP_DIR}/Contents/Resources/${ICON_FILE_NAME}"
SIGN_IDENTITY="${FASTCALC_CODESIGN_IDENTITY:--}"
RESOURCE_BUNDLE_SOURCE=""
RESOURCE_BUNDLE_NAME=""
RESOURCE_BUNDLE_DESTINATION=""

localization_root_for_bundle() {
  local bundle="$1"

  if [[ -f "${bundle}/Contents/Resources/en.lproj/Localizable.strings" ]] ||
     [[ -f "${bundle}/Contents/Resources/it.lproj/Localizable.strings" ]]
  then
    printf "%s\n" "${bundle}/Contents/Resources"
  elif [[ -f "${bundle}/en.lproj/Localizable.strings" ]] ||
       [[ -f "${bundle}/it.lproj/Localizable.strings" ]]
  then
    printf "%s\n" "${bundle}"
  else
    return 1
  fi
}

# Locate SwiftPM's generated resource bundle by its localization layout.
find_localization_bundle() {
  local build_release_dir="$1"
  local candidate=""

  for candidate in "${build_release_dir}"/*.bundle; do
    if [[ ! -d "${candidate}" ]]; then
      continue
    fi

    if localization_root_for_bundle "${candidate}" >/dev/null; then
      printf "%s\n" "${candidate}"
      return 0
    fi
  done

  return 1
}

# Mirror SwiftPM localizations into the standard macOS bundle layout.
copy_localizations_to_main_resources() {
  local source_bundle="$1"
  local destination_resources="$2"
  local source_root=""
  local localization_dir=""
  local copied_any=0

  source_root="$(localization_root_for_bundle "${source_bundle}")"
  for localization_dir in "${source_root}"/*.lproj; do
    if [[ ! -d "${localization_dir}" ]]; then
      continue
    fi

    cp -R "${localization_dir}" "${destination_resources}/"
    copied_any=1
  done

  if [[ "${copied_any}" -eq 0 ]]; then
    printf "Errore: nessuna directory .lproj trovata in %s\n" "${source_bundle}" >&2
    return 1
  fi
}

require_command() {
  local command_name="$1"
  if ! command -v "${command_name}" >/dev/null 2>&1; then
    printf "Errore: comando richiesto non trovato: %s\n" "${command_name}" >&2
    exit 1
  fi
}

for command_name in swift lipo codesign ditto hdiutil plutil; do
  require_command "${command_name}"
done

if [[ -n "${FASTCALC_VERSION:-}" ]]; then
  APP_VERSION="${FASTCALC_VERSION}"
elif VERSION_TAG="$(git -C "${ROOT_DIR}" describe --tags --exact-match --match 'v[0-9]*.[0-9]*.[0-9]*' HEAD 2>/dev/null)"; then
  APP_VERSION="${VERSION_TAG#v}"
else
  APP_VERSION="1.0.0"
fi

if [[ ! "${APP_VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+([.-][0-9A-Za-z.-]+)?$ ]]; then
  printf "Errore: versione non valida '%s'. Usa semantic versioning, es. 1.2.3.\n" "${APP_VERSION}" >&2
  exit 1
fi

BUILD_NUMBER="${FASTCALC_BUILD_NUMBER:-}"
if [[ -z "${BUILD_NUMBER}" ]]; then
  if BUILD_NUMBER="$(git -C "${ROOT_DIR}" rev-list --count HEAD 2>/dev/null)"; then
    :
  else
    BUILD_NUMBER="$(date +%Y%m%d%H%M%S)"
  fi
fi

if [[ ! "${BUILD_NUMBER}" =~ ^[0-9]+$ ]]; then
  printf "Errore: numero build non valido '%s'.\n" "${BUILD_NUMBER}" >&2
  exit 1
fi

printf "\n==> Versione %s, build %s, firma %s\n" "${APP_VERSION}" "${BUILD_NUMBER}" "${SIGN_IDENTITY}"

printf "\n==> Pulizia output precedenti\n"
rm -rf "${DIST_DIR}" "${BUILD_ARM_DIR}" "${BUILD_X86_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"

printf "\n==> Build release arm64\n"
swift build -c release --arch arm64 --scratch-path "${BUILD_ARM_DIR}"

printf "\n==> Build release x86_64\n"
# Current Command Line Tools ship arm64-only Swift compatibility archives. This
# flag prevents the linker from requiring those archives for the x86_64 slice.
swift build -c release --arch x86_64 \
  --scratch-path "${BUILD_X86_DIR}" \
  -Xswiftc -disable-autolinking-runtime-compatibility

printf "\n==> Risoluzione bundle risorse SwiftPM\n"
if RESOURCE_BUNDLE_SOURCE="$(find_localization_bundle "${BUILD_ARM_DIR}/release")"; then
  :
elif RESOURCE_BUNDLE_SOURCE="$(find_localization_bundle "${BUILD_X86_DIR}/release")"; then
  :
else
  printf "Errore: nessun bundle risorse localizzazione trovato nelle build SwiftPM.\n" >&2
  exit 1
fi

RESOURCE_BUNDLE_NAME="$(basename "${RESOURCE_BUNDLE_SOURCE}")"
RESOURCE_BUNDLE_DESTINATION="${APP_DIR}/Contents/Resources/${RESOURCE_BUNDLE_NAME}"

printf "\n==> Creazione binario universal\n"
lipo -create \
  "${BUILD_ARM_DIR}/release/${EXECUTABLE_NAME}" \
  "${BUILD_X86_DIR}/release/${EXECUTABLE_NAME}" \
  -output "${BINARY_PATH}"
chmod +x "${BINARY_PATH}"

# DMG name depends on APP_VERSION; define it after APP_VERSION is known
DMG_NAME="${APP_NAME}-${APP_VERSION}-macOS-universal.dmg"
DMG_PATH="${DIST_DIR}/${DMG_NAME}"

printf "\n==> Scrittura Info.plist\n"
cat > "${PLIST_PATH}" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleIdentifier</key><string>com.fastcalc.app</string>
  <key>CFBundleIconFile</key><string>${ICON_FILE_NAME}</string>
  <key>CFBundleExecutable</key><string>${EXECUTABLE_NAME}</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${APP_VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
</dict>
</plist>
EOF
plutil -lint "${PLIST_PATH}" >/dev/null

printf "\n==> Copia icona app\n"
if [[ ! -f "${ICON_SOURCE_PATH}" ]]; then
  printf "Errore: icona non trovata in %s\n" "${ICON_SOURCE_PATH}" >&2
  exit 1
fi
cp "${ICON_SOURCE_PATH}" "${ICON_BUNDLE_PATH}"

printf "\n==> Copia risorse localizzazione SwiftPM\n"
if [[ ! -d "${RESOURCE_BUNDLE_SOURCE}" ]]; then
  printf "Errore: bundle risorse non trovato (%s)\n" "${RESOURCE_BUNDLE_SOURCE}" >&2
  exit 1
fi

cp -R "${RESOURCE_BUNDLE_SOURCE}" "${RESOURCE_BUNDLE_DESTINATION}"

printf "\n==> Copia localizzazioni nel main bundle (.lproj)\n"
copy_localizations_to_main_resources "${RESOURCE_BUNDLE_DESTINATION}" "${APP_DIR}/Contents/Resources"

if ! localization_root_for_bundle "${RESOURCE_BUNDLE_DESTINATION}" >/dev/null; then
  printf "Errore: bundle risorse copiato ma privo di Localizable.strings localizzate.\n" >&2
  exit 1
fi

if [[ ! -f "${APP_DIR}/Contents/Resources/en.lproj/Localizable.strings" ]] && [[ ! -f "${APP_DIR}/Contents/Resources/it.lproj/Localizable.strings" ]]; then
  printf "Errore: localizzazioni non presenti in Contents/Resources del main bundle.\n" >&2
  exit 1
fi

printf "\n==> Firma bundle\n"
codesign --force --deep --sign "${SIGN_IDENTITY}" "${APP_DIR}"
codesign --verify --deep --strict "${APP_DIR}"

printf "\n==> Packaging zip\n"
ditto -c -k --sequesterRsrc --keepParent "${APP_DIR}" "${ZIP_PATH}"

printf "\n==> Creazione DMG\n"
# Create a temporary staging folder containing the .app and an Applications symlink
STAGING_DIR="$(mktemp -d "${ROOT_DIR}/dist/${APP_NAME}.staging.XXXX")"
cp -R "${APP_DIR}" "${STAGING_DIR}/"
ln -s /Applications "${STAGING_DIR}/Applications"

# Create compressed DMG (UDZO)
hdiutil create -volname "${APP_NAME}" -srcfolder "${STAGING_DIR}" -ov -format UDZO "${DMG_PATH}"
rm -rf "${STAGING_DIR}"

printf "\n==> Verifica architetture binario\n"
lipo -info "${BINARY_PATH}"

printf "\nBuild completata.\n- App bundle: %s\n- Zip distribuzione: %s\n- DMG distribuzione: %s\n\n" "${APP_DIR}" "${ZIP_PATH}" "${DMG_PATH}"
