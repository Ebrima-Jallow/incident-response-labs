# Incident Response Labs

Hands-on SOC and incident response labs, written up the way I would document a real case: what I saw, how I pivoted, what I removed, how I verified, and what I would alert on next time.

Every lab includes:

- **A case write-up** with annotated screenshots, timeline, IOC table, MITRE ATT&CK mapping, detection ideas and lessons learned
- **A reproduction kit** of my own harmless scripts, so anyone can rebuild the scenario on a throwaway VM
- **A setup runbook** to build the lab environment step by step

## Labs

| # | Lab | Platform | Techniques | Skills |
| --- | --- | --- | --- | --- |
| 01 | [Hunting Backdoors on a Live Windows Host with PowerShell](01-powershell-live-investigation/) | Windows 10 | T1547.001, T1053.005, T1543.003, T1136.001, T1036, T1059.001, T1027.010 | Live triage, persistence hunting, baseline diffing, process ancestry, decoding encoded PowerShell |

More labs are on the way.

## Safety

The kits are for disposable, snapshotted lab VMs only. They contain no malware: stand-ins only listen on `127.0.0.1` or sleep, and make no outbound connections. Each kit has a teardown script.

## About me

**Ebrima Jallow**, focused on security monitoring and incident response, moving into SOC from AWS data center operations. GIAC GCIH, GSEC and GFACT. Northern Virginia.
[LinkedIn](https://www.linkedin.com/in/ebrima-jallow1/) · [GitHub](https://github.com/ebrima-jallow)

## License

Scripts and write-ups are released under the [MIT License](LICENSE). Screenshots are my own.
