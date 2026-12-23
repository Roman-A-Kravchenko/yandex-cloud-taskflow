#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../terraform"
python3 ../scripts/package_function.py
terraform version
terraform fmt -check -recursive -diff || formatting_failed=1
terraform init -input=false -backend=false
terraform validate
terraform test -filter=tests/foundation.tftest.hcl
exit "${formatting_failed:-0}"
