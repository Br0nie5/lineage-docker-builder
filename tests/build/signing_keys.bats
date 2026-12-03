#!/usr/bin/env bats

# Tests of scripts/build/signing_keys.sh: the key folder of the user, the keys generated for the
# template of the source tree and linked in it, and the signature of the package. The source tree
# holds what the script reads: two keys of build/make/target/product/security, a template whose
# keys.mk overrides two certificates, a make_key that creates a key and its certificate as the real
# one does (with a small EC key, for speed), exits with 1 like the real one (whose cleanup trap ends
# with 'exit 1') and records its calls, and an avbtool that writes the public key.

load '../test_helper'

SUBJECT='/C=FR/O=Tester/CN=Tester'

setup() {
    export BUILD_MOUNT="$BATS_TEST_TMPDIR/build"
    export WORK_DIR_NAME='lineage-23.2'
    export DEVICE='phone'
    export SIGN_BUILDS=true
    export SIGNING_KEYS_DIR="$BATS_TEST_TMPDIR/signing-keys"
    export SIGNING_KEYS_SUBJECT="$SUBJECT"
    export MAKE_KEY_CALLS_FILE="$BATS_TEST_TMPDIR/make-key-calls"
    SOURCE="$BUILD_MOUNT/lineage-23.2/src"
    TREE_KEYS="$SOURCE/vendor/lineage-priv/keys"
    mkdir -p "$SIGNING_KEYS_DIR" "$SOURCE/build/make/target/product/security" "$SOURCE/development/tools" \
        "$SOURCE/lineage/scripts/lineage-priv-template" "$SOURCE/external/avb"
    touch "$SOURCE/build/make/target/product/security/platform.pk8" "$SOURCE/build/make/target/product/security/testkey.pk8"
    cat > "$SOURCE/lineage/scripts/lineage-priv-template/keys.mk" <<'MAKEFILE'
PRODUCT_CERTIFICATE_OVERRIDES := \
    com.example.apex:com.example.apex.certificate.override \
    ExampleApk:com.example.apk.certificate.override
MAKEFILE
    ln -s testkey.pk8 "$SOURCE/lineage/scripts/lineage-priv-template/releasekey.pk8"
    cat > "$SOURCE/development/tools/make_key" <<'SCRIPT'
#!/bin/bash
trap 'echo; exit 1' EXIT
read -p "Enter password for '$1' (blank for none; password will be visible): " \
  password
echo "$(basename "$1") 2048 $2" >> "$MAKE_KEY_CALLS_FILE"
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$1.key" 2>/dev/null
openssl pkcs8 -topk8 -nocrypt -in "$1.key" -outform DER -out "$1.pk8"
openssl req -new -x509 -key "$1.key" -subj "$2" -days 1 -out "$1.x509.pem" 2>/dev/null
rm "$1.key"
SCRIPT
    cat > "$SOURCE/external/avb/avbtool.py" <<'SCRIPT'
import sys
arguments = sys.argv[1:]
with open(arguments[arguments.index("--output") + 1], "w") as output:
    output.write("public key of " + arguments[arguments.index("--key") + 1])
SCRIPT
}

#############################################
#   Create a key without a password and its certificate, as make_key does
# Usage: create_key <name>
#############################################

create_key() {
    MAKE_KEY_CALLS_FILE=/dev/null bash "$SOURCE/development/tools/make_key" "$SIGNING_KEYS_DIR/$1" "$SUBJECT" < /dev/null > /dev/null || true
}

#############################################
#   Print the SHA-256 fingerprint of a certificate
# Usage: fingerprint_of <certificate>
#############################################

fingerprint_of() {
    openssl x509 -in "$1" -noout -fingerprint -sha256 | cut -d= -f2
}

@test "Should generate the keys the folder lacks, never replacing one, and link them in the source tree" {
    create_key platform
    platform_key_before="$(sha256sum < "$SIGNING_KEYS_DIR/platform.pk8")"

    run "$SCRIPTS_DIRECTORY/build/signing_keys.sh" install

    [ "$status" -eq 0 ]
    [ "$(sort "$MAKE_KEY_CALLS_FILE")" = "$(printf '%s\n' "avb 4096 $SUBJECT" "com.example.apex.certificate.override 4096 $SUBJECT" "com.example.apk.certificate.override 4096 $SUBJECT" "testkey 2048 $SUBJECT")" ]
    [ "$(sha256sum < "$SIGNING_KEYS_DIR/platform.pk8")" = "$platform_key_before" ]
    [ "$(stat -c %a "$SIGNING_KEYS_DIR/testkey.pk8")" = 600 ]
    [ "$(readlink "$TREE_KEYS/testkey.pk8")" = "$SIGNING_KEYS_DIR/testkey.pk8" ]
    [ "$(readlink "$TREE_KEYS/releasekey.pk8")" = testkey.pk8 ]
    [ "$(cat "$SIGNING_KEYS_DIR/avb_custom_key.bin")" = "public key of $SIGNING_KEYS_DIR/avb.pk8" ]
    grep -q 'name: "com.example.apex.certificate.override",' "$TREE_KEYS/Android.bp"
    [[ "$output" == *"[SUCCESS] Signing with the keys of $SIGNING_KEYS_DIR (SHA-256 $(fingerprint_of "$SIGNING_KEYS_DIR/testkey.x509.pem")), linked in vendor/lineage-priv/keys."* ]]

    : > "$MAKE_KEY_CALLS_FILE"
    SIGN_BUILDS=false run "$SCRIPTS_DIRECTORY/build/signing_keys.sh" install

    [ "$status" -eq 0 ]
    [ ! -e "$SOURCE/vendor/lineage-priv" ]
    [ ! -s "$MAKE_KEY_CALLS_FILE" ]
}

@test "Should refuse to generate keys in a key folder it cannot write to, naming the missing ones" {
    create_key testkey
    chmod 555 "$SIGNING_KEYS_DIR"

    run "$SCRIPTS_DIRECTORY/build/signing_keys.sh" install

    chmod 755 "$SIGNING_KEYS_DIR"
    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] 4 key(s) missing in $SIGNING_KEYS_DIR (platform com.example.apex.certificate.override com.example.apk.certificate.override avb), and the build cannot write there to generate them: mount it without :ro."* ]]
}

@test "Should refuse to remove a keys folder of the source tree it did not create" {
    mkdir -p "$TREE_KEYS"

    SIGN_BUILDS=false run "$SCRIPTS_DIRECTORY/build/signing_keys.sh" install

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] $TREE_KEYS was not created by the builder"* ]]
    [ -d "$TREE_KEYS" ]
}

@test "Should accept keys that open without a password, and refuse one that needs a password" {
    create_key testkey

    run "$SCRIPTS_DIRECTORY/build/signing_keys.sh" check
    [ "$status" -eq 0 ]
    [[ "$output" == *"[SUCCESS] Signing: 1 key(s) in $SIGNING_KEYS_DIR, the packages signed with the certificate of SHA-256 fingerprint $(fingerprint_of "$SIGNING_KEYS_DIR/testkey.x509.pem")."* ]]

    create_key platform
    openssl pkcs8 -topk8 -inform DER -in "$SIGNING_KEYS_DIR/platform.pk8" -outform DER -passout pass:secret -out "$SIGNING_KEYS_DIR/locked"
    mv "$SIGNING_KEYS_DIR/locked" "$SIGNING_KEYS_DIR/platform.pk8"
    run "$SCRIPTS_DIRECTORY/build/signing_keys.sh" check
    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] $SIGNING_KEYS_DIR/platform.pk8 cannot be opened without a password."* ]]
}

@test "Should refuse SIGN_BUILDS=true without a key folder" {
    rmdir "$SIGNING_KEYS_DIR"

    run "$SCRIPTS_DIRECTORY/build/signing_keys.sh" check

    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] SIGN_BUILDS=true but $SIGNING_KEYS_DIR does not exist. Mount your key folder there"* ]]
}

@test "Should accept a package signed with the keys, and refuse one signed with another key" {
    create_key testkey
    create_key otherkey
    product_directory="$SOURCE/out/target/product/phone"
    mkdir -p "$product_directory/META-INF/com/android"
    cp "$SIGNING_KEYS_DIR/testkey.x509.pem" "$product_directory/META-INF/com/android/otacert"
    (cd "$product_directory" && zip -q -r lineage-23.2-20261201-UNOFFICIAL-phone.zip META-INF)

    run "$SCRIPTS_DIRECTORY/build/signing_keys.sh" verify
    [ "$status" -eq 0 ]
    [[ "$output" == *"[SUCCESS] lineage-23.2-20261201-UNOFFICIAL-phone.zip is signed with the keys of $SIGNING_KEYS_DIR"* ]]

    cp "$SIGNING_KEYS_DIR/otherkey.x509.pem" "$product_directory/META-INF/com/android/otacert"
    (cd "$product_directory" && zip -q -r lineage-23.2-20261202-UNOFFICIAL-phone.zip META-INF)
    touch -d '+1 minute' "$product_directory/lineage-23.2-20261202-UNOFFICIAL-phone.zip"
    run "$SCRIPTS_DIRECTORY/build/signing_keys.sh" verify
    [ "$status" -eq 1 ]
    [[ "$output" == *"[ERROR] lineage-23.2-20261202-UNOFFICIAL-phone.zip is signed with $(fingerprint_of "$SIGNING_KEYS_DIR/otherkey.x509.pem"), not with the keys of $SIGNING_KEYS_DIR"* ]]
}
