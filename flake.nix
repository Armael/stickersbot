{
  description = "Stickersbot";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

    pyproject-nix = {
      url = "github:pyproject-nix/pyproject.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    uv2nix = {
      url = "github:pyproject-nix/uv2nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.pyproject-nix.follows = "pyproject-nix";
    };

    pyproject-build-systems = {
      url = "github:pyproject-nix/build-system-pkgs";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.pyproject-nix.follows = "pyproject-nix";
      inputs.uv2nix.follows = "uv2nix";
    };
  };

  outputs = {
    self,
    nixpkgs,
    uv2nix,
    pyproject-nix,
    pyproject-build-systems,
    ...
  }:
  let
    pkgs = nixpkgs.legacyPackages.x86_64-linux;
    python = pkgs.python312;

    workspace = uv2nix.lib.workspace.loadWorkspace {
      workspaceRoot = ./.;
    };

    pyprojectOverrides = final: prev: {
      numba = prev.numba.overrideAttrs (old: {
        buildInputs = (old.buildInputs or [])
          ++ [ pkgs.onetbb ];
      });
    };

    pythonSet =
      (pkgs.callPackage pyproject-nix.build.packages {
        inherit python;
      }).overrideScope (
        nixpkgs.lib.composeManyExtensions [
          pyproject-build-systems.overlays.default
          (workspace.mkPyprojectOverlay {
            sourcePreference = "wheel";
          })
          pyprojectOverrides
        ]
      );

    venv = pythonSet.mkVirtualEnv
      "stickersbot-env"
      workspace.deps.default;

    package = pkgs.callPackages pyproject-nix.build.util { };

    stickersbot = package.mkApplication {
      inherit venv;
      package = pythonSet.stickersbot;
    };

  in
  {
    packages.x86_64-linux.default = stickersbot;
    packages.x86_64-linux.stickersbot = stickersbot;

    nixosModules.default = { config, lib, pkgs, ... }: {
      users.groups.stickersbot = {};

      users.users.stickersbot = {
        isSystemUser = true;
        group = "stickersbot";
        home = "/var/lib/stickersbot";
        createHome = true;
        description = "Stickersbot service user";
      };

      environment.systemPackages = [
        self.packages.x86_64-linux.default
        pkgs.deltachat-rpc-server
      ];

      systemd.services.stickersbot = {
        description = "Stickersbot service";

        wantedBy = [ "multi-user.target" ];
        wants = [ "network-online.target" ];
        after = [ "network-online.target" ];

        path = [
          pkgs.deltachat-rpc-server
        ];

        serviceConfig = {
          Type = "simple";
          User = "stickersbot";
          Group = "stickersbot";

          ExecStart = "${self.packages.x86_64-linux.default}/bin/stickersbot serve";

          StateDirectory = "stickersbot";
          WorkingDirectory = "/var/lib/stickersbot";

          ExecStartPre = pkgs.writeShellScript "stickersbot-init" ''
            if [ ! -f /var/lib/stickersbot/account ]; then
              ${self.packages.x86_64-linux.default}/bin/stickersbot init DCACCOUNT:d.gaufr.es
              ${self.packages.x86_64-linux.default}/bin/stickersbot link > /var/lib/stickersbot/account
              echo "Initialized Stickersbot account:"
              cat /var/lib/stickersbot/account
            fi
          '';

          Restart = "on-failure";
        };
      };
    };

    devShells.x86_64-linux.default = pkgs.mkShell {
      packages = [
        pkgs.uv
      ];
    };
  };
}
