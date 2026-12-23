# Description
Universal image with utilities kubelet and helm, uses only binary files. Based on Ubuntu.

## Build

Versions come from `version.txt`; the Dockerfile has no defaults.

```bash
docker build $(sed 's/^/--build-arg /' version.txt) -f dockerfile.k8s -t k8s-tools .
```
