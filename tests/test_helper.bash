#!/usr/bin/env bash

# === TEST_HELPER (loaded by every test file: load '../test_helper') ===
#
# Helpers shared by the tests of the scripts. Each test works in its own $BATS_TEST_TMPDIR, which
# bats removes after it: the scripts run for real there (files, git), and the commands that look at
# the system (mountpoint, df, findmnt, du, repo) are replaced by stubs first on the PATH.

SCRIPTS_DIRECTORY="$(cd "$(dirname "${BASH_SOURCE[0]}")/../scripts" && pwd)"

#############################################
#   Put the folder of the stubs first on the PATH
# Usage: setup_stubs (in setup)
#############################################

setup_stubs() {
    STUBS_DIRECTORY="$BATS_TEST_TMPDIR/stubs"
    mkdir -p "$STUBS_DIRECTORY"
    PATH="$STUBS_DIRECTORY:$PATH"
}

#############################################
#   Replace a command by a stub that runs the given shell code
# Usage: stub_command <command> <shell code>
#
#   stub_command findmnt 'echo /'
#############################################

stub_command() {
    printf '#!/usr/bin/env bash\n%s\n' "$2" > "$STUBS_DIRECTORY/$1"
    chmod +x "$STUBS_DIRECTORY/$1"
}

#############################################
#   Create a git project with one committed file, config.mk, holding two lines
# Usage: create_git_project <directory>
#############################################

create_git_project() {
    mkdir -p "$1"
    printf 'line one\nline two\n' > "$1/config.mk"
    git -C "$1" init -q
    git -C "$1" add config.mk
    commit_all "$1" "Initial commit"
}

#############################################
#   Commit every change of a git project, with a fixed identity
# Usage: commit_all <directory> <message>
#############################################

commit_all() {
    git -C "$1" add -A
    git -C "$1" -c user.name=Tester -c user.email=tester@example.com commit -q -m "$2"
}

#############################################
#   Write a patch that creates the file added-<name>.txt, holding <name>
# Usage: write_new_file_patch <patch file> <name>
#############################################

write_new_file_patch() {
    mkdir -p "$(dirname "$1")"
    cat > "$1" <<EOF
diff --git a/added-$2.txt b/added-$2.txt
new file mode 100644
--- /dev/null
+++ b/added-$2.txt
@@ -0,0 +1 @@
+$2
EOF
}
