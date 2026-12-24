# Render offline so Talos can start Cilium before Flux needs pod networking.
data "helm_template" "cilium" {
  name         = "cilium"
  namespace    = "kube-system"
  repository   = "https://helm.cilium.io"
  chart        = "cilium"
  version      = "1.20.6"
  kube_version = trimprefix(var.kubernetes_version, "v")
  values       = [file("${path.module}/cilium-values.yaml")]
}
