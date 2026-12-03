#!/usr/bin/env bash

# Signs the build with the user's own keys when SIGN_BUILDS=true, the way LineageOS documents it:
# the template of the source tree, lineage/scripts/lineage-priv-template, installed as
# vendor/lineage-priv/keys, which the build includes when it exists. brunch then signs every APK
# and APEX, the package and the recovery with these keys: the recovery installs packages signed
# with them without a warning, and asks before installing any other.
# The keys live in $SIGNING_KEYS_DIR, a folder of the host mounted there, never in the build folder:
# the source tree only holds links to them. With SIGN_BUILDS=false, the build uses the public test
# keys of AOSP.
#
# Usage:
#   signing_keys.sh check         before the sync: checks the key folder, and that its keys open
#                                 without a password
#   signing_keys.sh install       after breakfast: generates the keys the build needs and the folder
#                                 lacks (never replacing one), then links them in
#                                 vendor/lineage-priv/keys; with SIGN_BUILDS=false, removes that
#                                 folder, so the build uses the test keys
#   signing_keys.sh verify        after the build: checks that the package is signed with the keys
#   signing_keys.sh fingerprint   prints the SHA-256 fingerprint of the certificate that signs the
#                                 packages, testkey.x509.pem
#
# The keys the build needs are those of the template: one per key of
# build/make/target/product/security (2048 bits), one per certificate override of its keys.mk
# (4096 bits: the APEXes and their APKs), and avb (4096 bits). A new LineageOS version can need new
# ones: they are generated on the next run. Generating a key needs SIGNING_KEYS_SUBJECT, and a key
# folder the build can write to.

#############################################
#   Init Script
#############################################

SCRIPT_PATH=$(realpath "$0")
SCRIPT_DIRECTORY=$(dirname "$SCRIPT_PATH")

# shellcheck source=../utils/init_script.sh
source "$SCRIPT_DIRECTORY/../utils/init_script.sh"
# shellcheck source=work_paths.sh
source "$BUILD_DIRECTORY/work_paths.sh"

require_boolean SIGN_BUILDS
require SIGNING_KEYS_DIR

# The template of LineageOS, and where the build looks for it, relative to the source tree.
TEMPLATE_DIRECTORY="lineage/scripts/lineage-priv-template"
TREE_KEYS_DIRECTORY="vendor/lineage-priv/keys"
# Marks the folder of the source tree as created by this script, which may then remove it.
CREATED_MARKER_FILE=".created-by-lineage-builder"
# The certificate of the packages: the template signs them with testkey (releasekey links to it).
PACKAGE_CERTIFICATE_FILE="$SIGNING_KEYS_DIR/testkey.x509.pem"

#############################################
#   Print the SHA-256 fingerprint of a certificate read on the standard input
# Usage: certificate_fingerprint < <certificate>
#############################################

certificate_fingerprint() {
    openssl x509 -noout -fingerprint -sha256 | cut -d= -f2
}

#############################################
#   Print the certificates the template's keys.mk overrides, one per line
# Usage: list_override_certificates (from the source tree)
#############################################

list_override_certificates() {
    { grep -o ':[^[:space:]]*override' "$TEMPLATE_DIRECTORY/keys.mk" || true; } | sed 's/^://' | sort -u
}

#############################################
#   Print the keys the build needs, one "<name> <bits>" per line
# Usage: list_needed_keys (from the source tree)
#############################################

list_needed_keys() {
    local key
    for key in build/make/target/product/security/*.pk8; do
        [[ -f "$key" ]] && echo "$(basename "$key" .pk8) 2048"
    done
    list_override_certificates | sed 's/$/ 4096/'
    echo "avb 4096"
}

#############################################
#   Generate a key and its certificate in $SIGNING_KEYS_DIR, without a password
# Usage: generate_key <name> <bits> (from the source tree)
#############################################

# The same as the template's make_key.sh, with the user's subject: make_key of the source tree,
# with the size of the key changed and its password prompt removed. make_key exits with 1 even when
# it succeeds (its cleanup trap ends with 'exit 1'), so its files are checked instead of its status.
generate_key() {
    bash <(sed "s/2048/$2/;/Enter password/,+1d" development/tools/make_key) \
        "$SIGNING_KEYS_DIR/$1" "$SIGNING_KEYS_SUBJECT" > /dev/null || true
    [[ -s "$SIGNING_KEYS_DIR/$1.pk8" && -s "$SIGNING_KEYS_DIR/$1.x509.pem" ]] \
        || error_exit "make_key could not create the key $SIGNING_KEYS_DIR/$1 (see its errors above)."
    chmod 600 "$SIGNING_KEYS_DIR/$1.pk8"
}

#############################################
#   Remove the keys folder of the source tree, when this script created it
# Usage: remove_tree_keys (from the source tree)
#############################################

remove_tree_keys() {
    [[ -e "$TREE_KEYS_DIRECTORY" ]] || return 0
    [[ -f "$TREE_KEYS_DIRECTORY/$CREATED_MARKER_FILE" ]] \
        || error_exit "$SOURCE_DIRECTORY/$TREE_KEYS_DIRECTORY was not created by the builder: move it out of the source tree, the builder manages this folder."
    rm -r "$TREE_KEYS_DIRECTORY"
    rmdir --ignore-fail-on-non-empty "$(dirname "$TREE_KEYS_DIRECTORY")"
}

#############################################
#   Check the key folder before the sync
# Usage: check_keys
#############################################

check_keys() {
    local key key_count=0
    if [[ "$SIGN_BUILDS" == false ]]; then
        log "INFO" "SIGN_BUILDS=false: the build is signed with the public test keys of AOSP."
        return 0
    fi
    [[ -d "$SIGNING_KEYS_DIR" ]] \
        || error_exit "SIGN_BUILDS=true but $SIGNING_KEYS_DIR does not exist. Mount your key folder there (-v ~/.android-certs:$SIGNING_KEYS_DIR)."
    while IFS= read -r key; do
        [[ -f "${key%.pk8}.x509.pem" ]] || error_exit "$key has no certificate, ${key%.pk8}.x509.pem."
        openssl pkcs8 -inform DER -nocrypt -in "$key" -out /dev/null 2>/dev/null < /dev/null \
            || error_exit "$key cannot be opened without a password. The build signs without anyone to type one: use keys without a password, and protect the folder instead."
        key_count=$((key_count + 1))
    done < <(find "$SIGNING_KEYS_DIR" -maxdepth 1 -name '*.pk8' | sort)
    if [[ ! -f "$PACKAGE_CERTIFICATE_FILE" ]]; then
        require SIGNING_KEYS_SUBJECT
        [[ -w "$SIGNING_KEYS_DIR" ]] || error_exit "$SIGNING_KEYS_DIR has no keys yet, and the build cannot write there to generate them: mount it without :ro."
        log "INFO" "Signing: $SIGNING_KEYS_DIR has no keys yet: they will be generated after the sync, for $SIGNING_KEYS_SUBJECT."
        return 0
    fi
    log "SUCCESS" "Signing: $key_count key(s) in $SIGNING_KEYS_DIR, the packages signed with the certificate of SHA-256 fingerprint $(certificate_fingerprint < "$PACKAGE_CERTIFICATE_FILE")."
}

#############################################
#   Generate the missing keys, and link them in the source tree
# Usage: install_keys
#############################################

install_keys() {
    local name bits missing=() missing_names="" key
    cd "$SOURCE_DIRECTORY"
    remove_tree_keys
    if [[ "$SIGN_BUILDS" == false ]]; then
        log "INFO" "SIGN_BUILDS=false: no keys in the source tree, the build uses the public test keys."
        return 0
    fi
    [[ -d "$TEMPLATE_DIRECTORY" ]] \
        || error_exit "$TEMPLATE_DIRECTORY is missing: this LineageOS version cannot be signed by the builder (it needs LineageOS 21 or later)."

    while IFS=' ' read -r name bits; do
        [[ -f "$SIGNING_KEYS_DIR/$name.pk8" && -f "$SIGNING_KEYS_DIR/$name.x509.pem" ]] && continue
        [[ ! -e "$SIGNING_KEYS_DIR/$name.pk8" && ! -e "$SIGNING_KEYS_DIR/$name.x509.pem" ]] \
            || error_exit "$SIGNING_KEYS_DIR/$name has a key or a certificate but not both. The builder never replaces a key: restore the missing file from your backup."
        missing+=("$name $bits")
        missing_names="${missing_names:+$missing_names }$name"
    done < <(list_needed_keys)
    if [[ "${#missing[@]}" -gt 0 ]]; then
        [[ -w "$SIGNING_KEYS_DIR" ]] \
            || error_exit "${#missing[@]} key(s) missing in $SIGNING_KEYS_DIR ($missing_names), and the build cannot write there to generate them: mount it without :ro."
        require SIGNING_KEYS_SUBJECT
        for key in "${missing[@]}"; do
            IFS=' ' read -r name bits <<< "$key"
            generate_key "$name" "$bits"
        done
        log "SUCCESS" "Generated ${#missing[@]} key(s) in $SIGNING_KEYS_DIR: $missing_names. Back the folder up: without it, no update of these builds can ever be installed over them."
    fi
    if [[ ! -f "$SIGNING_KEYS_DIR/avb_custom_key.bin" ]]; then
        python3 external/avb/avbtool.py extract_public_key --key "$SIGNING_KEYS_DIR/avb.pk8" --output "$SIGNING_KEYS_DIR/avb_custom_key.bin"
    fi

    mkdir -p "$(dirname "$TREE_KEYS_DIRECTORY")"
    cp -a "$TEMPLATE_DIRECTORY" "$TREE_KEYS_DIRECTORY"
    touch "$TREE_KEYS_DIRECTORY/$CREATED_MARKER_FILE"
    # The Android.bp of the template's keys.sh: a certificate module per override of keys.mk.
    {
        echo "// DO NOT EDIT THIS FILE MANUALLY"
        for name in $(list_override_certificates); do
            printf '\nandroid_app_certificate {\n    name: "%s",\n    certificate: "%s",\n}\n' "$name" "$name"
        done
    } > "$TREE_KEYS_DIRECTORY/Android.bp"
    while IFS=' ' read -r name bits; do
        ln -sf "$SIGNING_KEYS_DIR/$name.pk8" "$TREE_KEYS_DIRECTORY/$name.pk8"
        ln -sf "$SIGNING_KEYS_DIR/$name.x509.pem" "$TREE_KEYS_DIRECTORY/$name.x509.pem"
    done < <(list_needed_keys)
    ln -sf "$SIGNING_KEYS_DIR/avb_custom_key.bin" "$TREE_KEYS_DIRECTORY/avb_custom_key.bin"
    log "SUCCESS" "Signing with the keys of $SIGNING_KEYS_DIR (SHA-256 $(certificate_fingerprint < "$PACKAGE_CERTIFICATE_FILE")), linked in $TREE_KEYS_DIRECTORY."
}

#############################################
#   Check that the newest package is signed with the keys
# Usage: verify_package
#############################################

verify_package() {
    local package package_fingerprint expected_fingerprint
    [[ "$SIGN_BUILDS" == true ]] || return 0
    package="$(newest_package)"
    [[ -n "$package" ]] || error_exit "No package in $SOURCE_DIRECTORY/out/target/product/$DEVICE to verify."
    package_fingerprint="$(unzip -p "$package" META-INF/com/android/otacert | certificate_fingerprint || true)"
    expected_fingerprint="$(certificate_fingerprint < "$PACKAGE_CERTIFICATE_FILE")"
    [[ "$package_fingerprint" == "$expected_fingerprint" ]] \
        || error_exit "$(basename "$package") is signed with ${package_fingerprint:-an unreadable certificate}, not with the keys of $SIGNING_KEYS_DIR ($expected_fingerprint). Do not publish it."
    log "SUCCESS" "$(basename "$package") is signed with the keys of $SIGNING_KEYS_DIR ($expected_fingerprint)."
}

#############################################
#   Main
#############################################

case "${1:-}" in
    check) check_keys ;;
    install) install_keys ;;
    verify) verify_package ;;
    fingerprint) certificate_fingerprint < "$PACKAGE_CERTIFICATE_FILE" ;;
    *) error_exit "Usage: signing_keys.sh check|install|verify|fingerprint" ;;
esac
