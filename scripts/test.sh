#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if [ "$#" -ne 0 ]; then
    echo 'usage: scripts/test.sh' >&2
    exit 2
fi

python3 tools/webos26/introspect/tests/dump_test.py
python3 webos26/tests/control_test.py
for script in tools/webos26/controller/*.sh tools/webos26/introspect/collect.sh \
              webos26/payload/*.sh scripts/build.sh; do
    sh -n "$script"
done
