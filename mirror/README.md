# Mirror

Polyclave never pulls charts or images from their upstream projects at deploy time. They are copied once into our registry, and clusters pull only from there ([ADR 0009](../adr/0009-mirror-and-pin-open-source-components.md)).

| What | Listed in | Copied to |
| --- | --- | --- |
| Helm charts | [`platform/apps/values.yaml`](../platform/apps/values.yaml) | `ghcr.io/polyclave/charts/<chart>:<version>` |
| Container images | [`images.txt`](images.txt) | `ghcr.io/polyclave/mirror/<path without the registry>:<tag>` |

The mirror is public: clusters (yours too, if you follow our docs) pull without credentials. Confidential images will use a separate, private registry.

## Scripts

| Script | Kind | What it does |
| --- | --- | --- |
| `scripts/mirror/mirror-artifacts.sh` | CHANGES ghcr.io | Copies anything not yet mirrored, refuses to overwrite a copy with different content, then checks every copy is public and lists any that are not |
| `scripts/mirror/check-images.sh` | READ-ONLY | Renders every chart as Argo CD will and confirms each image comes from the mirror and is listed in `images.txt` |

Needs: `helm`, `crane`, `gh` signed in with the `write:packages` scope, `python3-yaml` (all installed by [`scripts/admin/03-install-tools.sh`](../scripts/admin/README.md)).

New packages on GitHub start private. After the first mirror run, make each one public once (the script prints the links); later versions keep the setting.
