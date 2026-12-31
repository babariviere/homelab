# Keep upstream rules and the fallback for unrelated registry pulls.
if .default == [{"type":"insecureAcceptAnything"}] then
  # bootc --enforce-container-sigpolicy rejects an insecure global default.
  # Preserve the old fallback for known transports, not for new transports.
  reduce ["docker","dir","docker-archive","containers-storage","docker-daemon",
          "oci","oci-archive","atomic","tarball","sif"][] as $t (.;
    .transports[$t][""] //= .default) |
  .default = [{"type":"reject"}]
else . end |
.transports.docker //= {} |
reduce ["home-os","forge-os","hermes-os","caddy"][] as $name (.;
  ("ghcr.io/babariviere/" + $name) as $repo |
  if any(.transports.docker | keys[]; startswith($repo + ":") or startswith($repo + "@"))
  then error("review more specific policy for " + $repo) else . end |
  [{
    type:"sigstoreSigned",
    keyPath:($ARGS.named.keyPath // "/usr/share/fleet/cosign.pub"),
    signedIdentity:{type:"matchRepository"}
  }] as $required |
  .transports.docker[$repo] as $existing |
  if (.transports.docker | has($repo) | not) or $existing == $required or
     ($ARGS.named.bootstrapKey != null and
      $existing == ($required | .[0] |= (del(.keyPath) | .keyData=$ARGS.named.bootstrapKey)))
  then .transports.docker[$repo] = $required
  else error("review existing policy for " + $repo) end)
