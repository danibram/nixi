#!/usr/bin/env bash
# Run Terraform against the encrypted state in secrets/terraform.
#
#   scripts/tf.sh plan
#   scripts/tf.sh apply
#
# The state and tfvars are decrypted into a private temporary directory and the
# state is encrypted back into secrets/ after every command, even a failed one.
set -euo pipefail

root=$(git -C "$(dirname "$0")" rev-parse --show-toplevel)
encrypted="$root/secrets/terraform"
identity=${AGE_IDENTITY:-$HOME/.ssh/scarif_ed25519}
recipient=$(ssh-keygen -y -f "$identity")

work=$(mktemp -d /tmp/nixi-tf.XXXXXXXX)
chmod 700 "$work"
trap 'rm -rf "$work"' EXIT

cp -R "$root/terraform" "$work/terraform"
mkdir -p "$work/hosts/hoth"
cp "$root/hosts/hoth/deploy_key.pub" "$work/hosts/hoth/"
age -d -i "$identity" -o "$work/terraform/terraform.tfstate" "$encrypted/terraform.tfstate.age"
age -d -i "$identity" -o "$work/terraform/terraform.tfvars" "$encrypted/terraform.tfvars.age"
before=$(shasum -a 256 < "$work/terraform/terraform.tfstate")

status=0
(cd "$work/terraform" && terraform init -input=false >/dev/null && terraform "$@") || status=$?

if [[ "$(shasum -a 256 < "$work/terraform/terraform.tfstate")" != "$before" ]]; then
  age -r "$recipient" -o "$encrypted/terraform.tfstate.age" "$work/terraform/terraform.tfstate"
  echo "The state changed. Commit secrets/terraform/terraform.tfstate.age."
fi
cp "$work/terraform/.terraform.lock.hcl" "$work/terraform/hoth-network.json" "$root/terraform/"
exit "$status"
