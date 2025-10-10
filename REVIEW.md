# Code Review Notes

## Critical Issues

1. **Broken package install command**
   - `install.sh` splits the long `apt-get install` command across two lines without a line-continuation character. As written, the shell executes `apt-get install … ca-certificates` and then tries to run a separate `udev` command, which will fail because `/bin/udev` does not exist. The installer therefore aborts before finishing. (See [`install.sh`](install.sh)).

2. **Passthrough toggle cannot reliably remove the return-traffic rule**
   - When disabling passthrough, `web/app.py` looks for the exact string `-A FORWARD -i eth0 -o wlan0 -m state --state ESTABLISHED,RELATED -j ACCEPT` in the `iptables -S` output. However, iptables normalizes this rule to `RELATED,ESTABLISHED` (and on newer kernels to `-m conntrack --ctstate RELATED,ESTABLISHED`). Because the text no longer matches, the cleanup code never deletes the rule, so every enable/disable cycle appends duplicates and the "disable" action leaves forwarding enabled. (See [`web/app.py`](web/app.py)).
