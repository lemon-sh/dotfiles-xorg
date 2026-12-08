#!/bin/sh
# Launch the appropriate guest integration agent for the current hypervisor.

case "$(systemd-detect-virt 2>/dev/null)" in
  oracle)
    command -v VBoxClient-all >/dev/null && exec VBoxClient-all
    ;;
  vmware)
    if command -v vmware-user-suid-wrapper >/dev/null; then
      exec vmware-user-suid-wrapper
    elif command -v vmware-user >/dev/null; then
      exec vmware-user
    fi
    ;;
  microsoft)
    # TODO: Hyper-V guest session integration (GPU-P / enhanced session)
    ;;
esac
