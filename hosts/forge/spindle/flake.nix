{
  inputs.tangled.url = "git+https://tangled.org/did:plc:j5hmlfdrwkvtxm7cjmu7j2is?rev=af4f4d69adfc252b6a06cf3394e37ddf6eb4a4e2&shallow=1";
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  # Tangled's workflow microVM still needs the 26.05 initrd module.
  # Use the archive because Nix's Git fetcher cannot clone this SHA-256 repo.
  inputs.spindle-exe.url = "https://tangled.org/babariviere.com/spindle-exe/archive/main.tar.gz";
  inputs.spindle-exe.inputs.tangled.follows = "tangled";
  outputs = inputs@{ nixpkgs, ... }: {
    nixosConfigurations.spindle = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = { inherit inputs; };
      modules = [
        ./guest.nix
        ({ pkgs, ... }: {
          networking.hostName = "spindle";
          system.stateVersion = "26.05";
          networking.firewall.allowedTCPPorts = [ 6555 ];
          services.tangled.spindle.server.admission = "closed";
          services.tangled.spindle.server.maxJobCount = 2;
          services.tangled.spindle.pipelines.workflowTimeout = "1h";
          services.tangled.spindle.pipelines.nixery.maxConcurrentWorkflows = 2;
          systemd.services.spindle.preStart = ''
            dir=/var/lib/secrets
            install -d -m 0700 "$dir"
            if ! test -s "$dir/spindle-key.pem"; then
              umask 077
              ${pkgs.openssl}/bin/openssl ecparam -name prime256v1 -genkey -noout -out "$dir/key.new"
              mv "$dir/key.new" "$dir/spindle-key.pem"
            fi
          '';
          virtualisation.vmVariant.virtualisation = {
            graphics = false;
            memorySize = 10240;
            cores = 4;
            diskSize = 24576;
            forwardPorts = [{ from = "host"; host.port = 6555; guest.port = 6555; }];
          };
        })
      ];
    };
  };
}
