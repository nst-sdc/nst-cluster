#!/usr/bin/env bash
set -euo pipefail

echo "[*] Purging kubeadm/kubelet/kubectl and wiping kubeadm state on: $(hostname)"
echo "[*] Time: $(date -Is)"

echo "[1/9] Stop services (kubelet, kubeadm-related)"
sudo systemctl stop kubelet 2>/dev/null || true
sudo systemctl disable kubelet 2>/dev/null || true

# If you previously installed k3s-agent and want to reset workers fully, stop it too.
sudo systemctl stop k3s-agent 2>/dev/null || true
sudo systemctl disable k3s-agent 2>/dev/null || true

echo "[2/9] Remove kubeadm manifests so kubelet can't respawn control-plane pods"
sudo rm -rf /etc/kubernetes/manifests 2>/dev/null || true

echo "[3/9] Kill any leftover kube components"
sudo pkill -f "kube-apiserver|kube-controller-manager|kube-scheduler|etcd" 2>/dev/null || true

echo "[4/9] kubeadm reset (best-effort)"
if command -v kubeadm >/dev/null 2>&1; then
  sudo kubeadm reset -f || true
else
  echo "    - kubeadm not found, skipping reset"
fi

echo "[5/9] Unmount anything under /var/lib/kubelet (tmpfs projected mounts)"
if mount | grep -q '/var/lib/kubelet'; then
  # Lazy unmount all kubelet mountpoints (deepest first)
  sudo findmnt -R /var/lib/kubelet -n -o TARGET | sort -r | sudo xargs -r umount -l || true
fi

echo "[6/9] Remove kubeadm/kubelet state directories"
sudo rm -rf /etc/kubernetes
sudo rm -rf /var/lib/kubelet
sudo rm -rf /var/lib/etcd
sudo rm -rf /etc/cni/net.d
sudo rm -rf /var/lib/cni
sudo rm -rf /opt/cni/bin 2>/dev/null || true  # safe on students nodes; remove if you want CNI fully clean

echo "[7/9] Purge kube packages (handles held packages)"
sudo apt-get purge -y --allow-change-held-packages kubeadm kubelet kubectl kubernetes-cni 2>/dev/null || true
sudo apt-get autoremove -y || true
sudo apt-mark unhold kubeadm kubelet kubectl 2>/dev/null || true

echo "[8/9] Reset common networking leftovers (best-effort)"
# Flush old iptables rules that kubeadm/CNI may have created (optional but helps when rebuilding)
sudo iptables -t nat -F 2>/dev/null || true
sudo iptables -F 2>/dev/null || true
sudo iptables -X 2>/dev/null || true

# If nftables is in use, don't fight it—k3s will program rules again.

echo "[9/9] Final status"
echo "    - 6443 listeners:"
sudo ss -lntp | grep ':6443' || echo "      (none)"
echo "    - kubelet present?"
systemctl is-enabled kubelet 2>/dev/null || echo "      (kubelet disabled/absent)"
echo "    - kubeadm binary?"
command -v kubeadm >/dev/null 2>&1 && echo "      kubeadm still present (unexpected)" || echo "      kubeadm not present ✅"

echo "[*] Done. Recommended: reboot this node before joining k3s again (clears any stuck mounts)."
