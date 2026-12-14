{ lib, inputs, ... }:
{
  imports =
    (map lib.custom.relativeToRoot (
      [
        "home/common/core"
      ]
      ++
        # Optional common modules
        (map (f: "home/common/optional/${f}") [
          "gnome-terminal.nix"
        ])

    ))
    ++ [ inputs.stylix.homeModules.stylix ];

}
