#!/bin/bash
# check-vm — before/after checks + one-time demo staging for the
# "RHEL hardening with Ansible Automation Platform" video (Part 2).
#
# Designed for the OpenShift web terminal of an AAP Developer Sandbox
# running the aap-sandbox-project VM. Install it with:
#
#   curl -fsSL https://raw.githubusercontent.com/ansible-tmm/ansible-rhel-hardening-demo/main/tools/check-vm.sh \
#     -o /wto/bin/downloaded/check-vm && chmod +x /wto/bin/downloaded/check-vm
#
#   check-vm          read-only state checks (run on camera, before/after)
#   check-vm stage    ONE-TIME pre-recording staging: installs and enables
#                     the cups/avahi services the hardening playbook
#                     disables, so the before/after delta is visible on
#                     camera. This deliberately dirties the services row
#                     of the baseline — intentional demo staging, see the
#                     video's pre-rec runbook. NEVER run 'stage' on camera.
#
# The namespace is auto-detected from the oc context; override with
# CHECK_VM_NS. The VM name defaults to aap-lab-validation; override
# with CHECK_VM_NAME.
set -u
umask 077
k=$(mktemp); trap 'rm -f "$k"' EXIT
ns="${CHECK_VM_NS:-$(oc config view --minify -o jsonpath='{..namespace}' 2>/dev/null)}"
vm="${CHECK_VM_NAME:-aap-lab-validation}"
[ -n "$ns" ] || { echo "could not detect namespace; set CHECK_VM_NS"; exit 1; }

ip=$(oc -n "$ns" get vmi "$vm" -o jsonpath='{.status.interfaces[0].ipAddress}')
oc -n "$ns" get secret "$vm-ssh" -o jsonpath='{.data.ssh-privatekey}' | base64 -d >"$k"
run() { ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -i "$k" cloud-user@"$ip" "$1"; }

if [ "${1:-}" = stage ]; then
  echo "== STAGING (pre-rec only): install + enable cups/avahi =="
  run 'sudo -n dnf -y -q install cups avahi && sudo -n systemctl enable --now cups avahi-daemon && echo STAGED'
  exit $?
fi

echo "== HOST =="
echo "$vm · $ip"

run '
echo "== ROOT LOGIN =="
sudo -n sshd -T | grep -E "^(permitrootlogin|passwordauthentication)"
echo "== FIREWALL =="
if rpm -q firewalld >/dev/null 2>&1; then
  sudo -n firewall-cmd --permanent --zone=public --list-services
  sudo -n firewall-cmd --permanent --zone=public --get-target
  printf "firewalld service: "; sudo -n systemctl is-active firewalld
else
  echo firewalld-not-installed
fi
echo "== PASSWORD AGING =="
grep -E "^PASS_(MAX|MIN|WARN)_DAYS" /etc/login.defs
if test -f /etc/security/pwquality.conf.d/99-hardening.conf; then
  sudo -n grep -E "^(minlen|minclass|maxrepeat)" /etc/security/pwquality.conf.d/99-hardening.conf
else
  echo no-pwquality-drop-in
fi
echo "== SERVICES =="
for s in cups avahi-daemon; do
  printf "%s: enabled=%s active=%s\n" "$s" "$(systemctl is-enabled "$s" 2>&1)" "$(systemctl is-active "$s" 2>&1)"
done
'
