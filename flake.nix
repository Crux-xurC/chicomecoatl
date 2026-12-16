{
  description = "Chicomecoatl — Lean verification over Xipe Totec's tables (crevice, manuscript, come)";

  inputs = {
    # The same nixpkgs revision as xipe_totec's and tezcatl's flake.nix: the
    # tables come from xipe_totec, and the target project is evaluated there,
    # so one pin keeps the same OCaml (a .cmt is read only by the OCaml that
    # wrote it) and the same Elixir/OTP.
    nixpkgs.url = "github:NixOS/nixpkgs/6201e203d09599479a3b3450ed24fa81537ebc4e";
  };

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      beamPackages = pkgs.beam.packages.erlang_27;
      ocamlPackages = pkgs.ocamlPackages;
    in
    {
      devShells.${system}.default = pkgs.mkShell {
        buildInputs = [
          # come (the control tower): leveling, seeding, ridging, harvest
          beamPackages.elixir
          beamPackages.erlang
        ] ++ (with ocamlPackages; [
          # crevice, manuscript, tending (compiler-libs ships with ocaml)
          ocaml
          dune_3
          findlib
          ocaml-lsp
          ocamlformat
          yojson
          bisect_ppx
          ppxlib   # bisect_ppx needs it at build time and does not bring it
          # the main table (a copy of the Book) and the entrance table in sqlite;
          # processing is sequential, so caqti.blocking and no lwt
          caqti
          caqti-driver-sqlite3
        ]) ++ [
          # sqlite's own shell, for reading the tables with SQL by hand
          pkgs.sqlite
          # Lean's toolchain alone (lean, lake; its core library), the version this
          # nixpkgs pins: the mapping table names the Lean it was checked with
          # (record R44). Not elan: it fetches toolchains by itself, outside the pin.
          # Libraries (lake packages) and a resident Lean REPL come at A7.
          pkgs.lean4
        ];

        shellHook = ''
          export ELIXIR_ERL_OPTIONS="+fnu"
          # `come` is an escript built at the repository's root (mix escript.build)
          export PATH="$PWD:$PATH"
          # come's table operations (--create, --put) call come_db, built by
          # dune in ocaml/ (dune build); COME_DB overrides
          export PATH="$PWD/ocaml/_build/default/bin:$PATH"
          echo "Chicomecoatl dev shell" >&2
        '';
      };
    };
}
