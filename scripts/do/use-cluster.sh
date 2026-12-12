# shellcheck shell=bash
# use-cluster.sh  [READ-ONLY]
# Points kubectl in your current shell at the Polyclave DigitalOcean cluster.
# Use it with source, not bash:   source scripts/do/use-cluster.sh
# Your usual ~/.kube/config is not changed; open a new shell to go back to it.

_pc_env="${POLYCLAVE_ENV:-$HOME/.polyclave/do.env}"
_pc_kube="${PC_HOME:-$HOME/.polyclave}/kubeconfig-do"
if [ ! -f "$_pc_kube" ]; then
  echo "No $_pc_kube yet. Run: bash scripts/do/30-verify-cluster.sh"
elif [ ! -f "$_pc_env" ]; then
  echo "No $_pc_env. See scripts/do/README.md."
else
  DIGITALOCEAN_ACCESS_TOKEN="$(grep '^DIGITALOCEAN_TOKEN=' "$_pc_env" | cut -d= -f2-)"
  export DIGITALOCEAN_ACCESS_TOKEN
  export KUBECONFIG="$_pc_kube"
  echo "kubectl now points at: $(kubectl config current-context 2>/dev/null)"
fi
unset _pc_env _pc_kube
