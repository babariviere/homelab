---
name: debug-tangled
description: Diagnose homelab knot or spindle reachability, missing repositories, SSH pushes, and pipeline failures.
---

# Debug Tangled

Start with the exact URL or Git remote, owner/name, action, and error. Use the affected client's network first. Choose the matching branch below. Get addresses from the operator inventory. Export `KNOT_HOST` and `SPINDLE_HOST` as DNS names without schemes or paths.

## Blank page or “Could not reach spindle”

Run `bash probe.sh` from this skill directory. It checks JSON, not just HTTP status. Repeat with `bash probe.sh <forge-LAN-IP>` or the public WAN IP: curl keeps the real hostname for TLS but bypasses DNS. A WAN-address test from inside the LAN is not an external vantage point.

- Normal probe fails, forced address works: compare `getent ahostsv4`, `tailscale dns query`, and public DNS for the failing hostname. An empty 200 from another host’s wildcard Caddy is not a forge response. Change only the resolver returning the wrong address.
- Both fail: on forge check `systemctl is-active forge-caddy knot spindle-vm` and the loopback upstreams in `hosts/forge/Caddyfile`. Test the failing upstream directly before changing firewall or TLS settings.
- Health passes, Pipelines fails: inspect the browser's actual `org.tangled.ci.queryPipelines` response for the repo DID, including HTTP status, JSON error, and CORS origin. Health alone does not test the UI request.

## Repo creation appears to fail

1. Determine whether the knot accepted the repo: `git ls-remote "https://${KNOT_HOST:?}/OWNER/NAME"`. Exit zero with no refs is normal for an empty repo. Find its DID via the owner's PDS: `com.atproto.repo.getRecord`, collection `org.tangled.repo.declaration`, rkey `NAME`, field `value.repo`. Match the DID and owner/name against the knot's `org.tangled.repo.manifest` record. If missing, inspect the create error instead of requesting a crawl.
2. Query `https://index.tangled.network/xrpc/com.atproto.sync.getRepoStatus?did=REPO_DID`. If Git and both records agree but the index says `RepoNotFound`, report index lag. With approval, request one recrawl:

   ```sh
   jq -nc --arg host "${KNOT_HOST:?}" '{hostname:$host}' | curl --fail-with-body --json @- \
     https://index.tangled.network/xrpc/com.atproto.sync.requestCrawl
   ```

3. Recheck index status, then open `https://tangled.org/OWNER/NAME` in a browser. Verify the owner, repo name, and Overview or empty-repo instructions. A 200 page saying `handle.invalid` is not success. Do not recreate a repo that already exists.

## Push or CI fails

- **SSH:** public TCP 22 forwards to Knot on 2222. A direct LAN or tailnet connection needs 2222; port 22 there is host administration. Verify the host key against forge before testing the exact SSH clone URL with `git ls-remote`. A successful read does not prove push access. For a first-push hash mismatch, compare the local Git object format with the target; preserve existing commits rather than reinitializing a real repo.
- **Spindle:** check the repo's selected spindle and the push trigger/branch. Query `org.tangled.ci.getPipeline` with the repo DID and pipeline ID. Report status, error and timestamps per workflow. Overlapping times prove concurrency; **both** terminal successes prove two successful runs. Read the failed step's logs before changing admission or VM limits.
