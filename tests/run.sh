#!/bin/bash
# Smoke test the image: Jupyter starts, wants a token and can run code, and
# the added packages and tools work.
#
#   tests/run.sh <image>
set -euo pipefail

image=${1:?usage: tests/run.sh <image>}
container=$(docker run -d -e JUPYTER_TOKEN=smoketest -p 127.0.0.1::8888 "$image")
trap 'docker rm -f "$container" >/dev/null' EXIT

fail() {
    echo "FAIL: $*" >&2
    docker logs "$container" >&2
    exit 1
}

for _ in $(seq 120); do
    status=$(docker inspect -f '{{.State.Status}} {{.State.Health.Status}}' "$container")
    [ "$status" = "running starting" ] || break
    sleep 1
done
[ "$status" = "running healthy" ] || fail "the container is not healthy: $status"

url="http://$(docker port "$container" 8888/tcp)"
code() {
    curl -sS -o /dev/null -w '%{http_code}' "$@"
}
[ "$(code "$url/api/contents")" = 403 ] || fail "files can be listed without the token"
[ "$(code -H 'Authorization: token smoketest' "$url/api/contents")" = 200 ] ||
    fail "files can't be listed with the token"
[ "$(code -H 'Authorization: token smoketest' "$url/lab")" = 200 ] || fail "JupyterLab does not load"
echo "notebook: Jupyter is healthy and wants a token"

docker exec -i "$container" python - <<'EOF' || fail "a notebook could not be run"
import nbformat
from nbconvert.preprocessors import ExecutePreprocessor

nb = nbformat.v4.new_notebook(cells=[nbformat.v4.new_code_cell(
    "import ipywidgets, jupyterlab, langchain_ollama\nprint(6 * 7)")])
ExecutePreprocessor(timeout=60).preprocess(nb)
assert nb.cells[0].outputs[0].text == "42\n", nb.cells[0].outputs
EOF
echo "notebook: ran a notebook with the added packages"

for tool in "7z i" "datamash --version" "git --version" "inkscape --version" "jq --version" \
    "tshark --version" "xelatex --version" "yara --version"; do
    docker exec "$container" sh -c "$tool" >/dev/null || fail "$tool"
done
echo "notebook: the added tools start"
