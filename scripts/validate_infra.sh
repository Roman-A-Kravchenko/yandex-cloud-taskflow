#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../terraform"
terraform version
terraform fmt -check -recursive -diff
terraform init -input=false -backend=false
terraform validate
terraform test -filter=tests/foundation.tftest.hcl
