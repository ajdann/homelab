# K3s host baseline

On the Ubuntu guest run `sudo bash /vagrant/scripts/host-baseline.sh`. Save the UTC timestamp, revision and status rows. Exit 1 means review requested. Exit 2 means the check lacks privileges. A missing service and an unreadable setting both require investigation.

Check local accounts and sudo membership against the operator list. Verify unattended upgrade history, reboot requirements and audit rotation separately. The timer shows scheduling only. Review SSH Match blocks using the effective Vagrant user and address. Record the owner and review date for a deliberate deviation.

Before changing SSH, keep a console and a second authenticated session available. Preserve the Vagrant key and forwarded SSH port. Validate the candidate config with sshd -t and test a new connection before closing the original. If access fails, restore the previous config from the console and reload ssh. Recheck the baseline after the next provision.
