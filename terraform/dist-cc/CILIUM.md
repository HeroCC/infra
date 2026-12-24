# Cilium on dist-cc

Terraform renders the Cilium chart and passes it to Talos as an inline bootstrap manifest. Cilium uses the local KubePrism endpoint and can start before Flux. Flux applies the ZeroTier address pool and announcement policy separately once Cilium has registered its CRDs.

The pool spans `10.242.0.200` through `10.242.0.250` on the existing CCloud ZeroTier link. Keep these addresses clear of manual ZeroTier member assignments. Only cluster nodes are granted ZeroTier's bridge permission so they receive ARP queries for the virtual IPs. Services using the pool should use `externalTrafficPolicy: Cluster` so any announcing node can reach the backends. Clients must be joined to CCloud with the managed subnet route enabled. [Cilium L2 announcements](https://docs.cilium.io/en/stable/network/l2-announcements/) · [ZeroTier ARP delivery](https://docs.zerotier.com/protocol/#special-handling-of-ipv4-arp-broadcasts)

After an announcement lease moves, clients that retain the old ARP entry can see an interruption until the entry expires. [Cilium failover behavior](https://docs.cilium.io/en/stable/network/l2-announcements/#failover)

## Existing cluster

Cilium 1.20.6 is pinned as a stable release. Its upstream end-to-end compatibility matrix currently goes through Kubernetes 1.36, so verify the datapath on dist-cc's Kubernetes 1.37.1 during the cutover. [Cilium compatibility matrix](https://docs.cilium.io/en/stable/network/kubernetes/compatibility/)

1. Schedule a maintenance window, take an etcd snapshot, and make sure the OpenStack consoles are reachable. Review the Terraform plan for in-place Talos configuration and ZeroTier member changes before applying it.
2. Apply the Terraform plan and wait for the Cilium DaemonSet to be ready. Use a same-version Kubernetes manifest sync to update the Talos inventory and prune its Flannel and kube-proxy resources. Check the dry run before running the same command without `--dry-run`.

   ```sh
   talosctl --nodes 10.242.0.50 upgrade-k8s --to 1.37.1 --manifests-reconcile-timeout=0 --dry-run
   ```

3. Confirm the Cilium DaemonSet is ready and the old DaemonSets are gone. Reboot nodes one at a time to clear old Flannel interfaces and kube-proxy rules and recreate pod sandboxes. Wait for each node and its Cilium agent to become ready before proceeding. Expect interruptions during the migration, including API downtime when the sole control plane reboots. [Talos manifest reconciliation](https://docs.siderolabs.com/kubernetes-guides/advanced-guides/inlinemanifests#how-talos-handles-manifest-resources)
4. Once Flux has reconciled `cilium-loadbalancers`, verify DNS and cross-node pod traffic. If the GitOps changes have yet to reach Flux's source branch, apply `clusters/cc-dist/cilium/zerotier-loadbalancers.yaml` directly after the Cilium CRDs are established. Create a temporary LoadBalancer Service in front of a test workload with `allocateLoadBalancerNodePorts: false`. Check that it receives an IP in the reserved range and that its application port responds from a separate CCloud member. Delete the temporary workload and Service after the check.

   ```sh
   kubectl -n kube-system rollout status daemonset/cilium
   kubectl -n kube-system get daemonsets
   kubectl get ciliumloadbalancerippools,ciliuml2announcementpolicies
   kubectl -n kube-system get leases | grep cilium-l2announce
   ```
