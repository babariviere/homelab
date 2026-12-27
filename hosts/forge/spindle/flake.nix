{
  inputs.tangled.url = "git+https://tangled.org/did:plc:j5hmlfdrwkvtxm7cjmu7j2is?rev=5cf4340ee26eaf3e772cc13770497e5b7b2f5248&shallow=1";
  inputs.nixpkgs.follows = "tangled/nixpkgs";
  # Tangled's workflow microVM still needs the 26.05 initrd module.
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
          # The qcow2 root has no partition table, so grow its ext4 filesystem
          # online before spindle starts after the sparse disk is resized.
          systemd.services.resize-spindle-root = {
            description = "Grow the ext4 root to fill the resized spindle disk";
            wantedBy = [ "multi-user.target" ];
            before = [ "spindle.service" "atticd.service" ];
            path = [ pkgs.e2fsprogs pkgs.util-linux ];
            serviceConfig.Type = "oneshot";
            script = ''
              dev=$(findmnt -n -o SOURCE /)
              resize2fs "$dev"
            '';
          };
          virtualisation.vmVariant.virtualisation = {
            graphics = false;
            memorySize = 10240;
            cores = 4;
            diskSize = 65536;
            forwardPorts = [{ from = "host"; host.port = 6555; guest.port = 6555; }];
          };
        })
      ];
    };
  };
}
