# Modules

One folder per platform module, in the [K8AI module format](https://k8ai.app/about/module-template/).

Script conventions:
- The header says READ-ONLY or CHANGES CLUSTER.
- Changing scripts list what they will change and ask first; `AUTO_APPROVE=1` skips the prompt.
- Long waits show progress.
- Versions come from `../versions.lock`, never `latest`.

Maturity levels: concept, implemented (lint passes), lab-tested (end-to-end output captured on kind or Proxmox), gpu-validated (run on real GPUs with hardware and versions recorded).
