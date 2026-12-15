# Keycloak operator (vendored)

The official Keycloak operator manifests, copied unchanged from
[keycloak/keycloak-k8s-resources](https://github.com/keycloak/keycloak-k8s-resources) at tag `26.8.2` into `26.8.2/`.
Keycloak publishes the operator as plain manifests, not a Helm chart, so the copy in Git is our mirror of them
([ADR 0009](../../../adr/0009-mirror-and-pin-open-source-components.md)).

`kustomization.yaml` (ours) points the operator image, and the Keycloak image it starts, at `ghcr.io/polyclave/mirror`.

To upgrade: copy the new tag's `kubernetes/` folder into a new `<version>/` folder, change the version in
`kustomization.yaml`, add both images to `mirror/images.txt`, mirror, and deploy from a branch.
