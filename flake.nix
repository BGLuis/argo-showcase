{
  description = "Argo Showcase (Argo Workflows + Argo CD + PUCMaps) local Kubernetes toolchain";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      supportedSystems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forAllSystems = f: nixpkgs.lib.genAttrs supportedSystems (system:
        f (import nixpkgs { inherit system; })
      );
    in
    {
      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            kubectl
            k3d
            kind
            kustomize
            kubernetes-helm
            argo-workflows
            argocd
            git
            jq
            curl
            awscli2
          ];

          shellHook = ''
            export KUBECONFIG="''${KUBECONFIG:-$HOME/.kube/config}"
          '';
        };
      });
    };
}
