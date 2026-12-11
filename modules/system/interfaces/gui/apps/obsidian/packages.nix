{
  nixpkgs.overlays = [
    (final: _prev: {
      obsidianPlugins =
        let
          mkObsidianPlugin =
            {
              owner,
              repo,
              version,
              hashes,
            }:
            let
              fetch =
                file:
                final.fetchurl {
                  url = "https://github.com/${owner}/${repo}/releases/download/${version}/${file}";
                  hash = hashes.${file};
                };
            in
            final.stdenvNoCC.mkDerivation {
              pname = "obsidian-plugin-${repo}";
              inherit version;
              dontUnpack = true;
              installPhase = ''
                mkdir -p $out
                cp ${fetch "main.js"} $out/main.js
                cp ${fetch "manifest.json"} $out/manifest.json
                cp ${fetch "styles.css"} $out/styles.css
              '';
            };
        in
        {
          livesync = mkObsidianPlugin {
            owner = "vrtmrz";
            repo = "obsidian-livesync";
            version = "1.0.54";
            hashes = {
              "main.js" = "sha256-RPk8L4f5A8Hl+e1t4kAY/QWbdzKTiePIrpbFI2ySJhQ=";
              "manifest.json" = "sha256-9RcFE5IPHGPUNUC77tpD101ghCfjGPwBJjaxWGssYBM=";
              "styles.css" = "sha256-6Pm1iBxPAEinMkW6hnnVxP2X67GCyr40XXWwbjP2jtQ=";
            };
          };

          importer = mkObsidianPlugin {
            owner = "obsidianmd";
            repo = "obsidian-importer";
            version = "3.2.0";
            hashes = {
              "main.js" = "sha256-w6oCfuTOFDGtGm/GmYZeXnb0kxGlvycIjzpaCa6vSlM=";
              "manifest.json" = "sha256-SDytM9pWr8dBoTLpoc4CTnRyQMY9SItoIaKoINSb23Y=";
              "styles.css" = "sha256-13Q5W51OgfKDdEltCjJ6Z6br5HrjBbRarxqxAvRqqd0=";
            };
          };

          journal-view = mkObsidianPlugin {
            owner = "RUverse";
            repo = "journal-view";
            version = "1.4.5";
            hashes = {
              "main.js" = "sha256-5yCUvQ+vLcjH9si/9a29Apd2Dg3MdLdth8KW3KcDY60=";
              "manifest.json" = "sha256-QGWXsKY+fM/GvyWy4PkY40ODExygn5yuCJ7wF49r/hA=";
              "styles.css" = "sha256-ChBdrSgDdwooMKOvil9k3NrMNjGZ0mJl/mxN4moVe4M=";
            };
          };

          tasks = mkObsidianPlugin {
            owner = "obsidian-tasks-group";
            repo = "obsidian-tasks";
            version = "8.7.0";
            hashes = {
              "main.js" = "sha256-BemHOh6fXhX7csJnrKznioQuhVE6lbD9e2bUaMWOy38=";
              "manifest.json" = "sha256-zWd18l4kk+0p87rofNau9ihfvBkbfkVALYQURsVWXpU=";
              "styles.css" = "sha256-huKXQCc3pk0dLxzQPdKlxBFHImjLRNX8UzL+zRt96vM=";
            };
          };

          task-board = mkObsidianPlugin {
            owner = "tu2-atmanand";
            repo = "Task-Board";
            version = "1.10.13";
            hashes = {
              "main.js" = "sha256-Pxsv8Jg7mXxXHjUQ1gdTp1GMdKNvIfVd7YJ3+GL+tk0=";
              "manifest.json" = "sha256-SxkWCxD0w1vu1SnsPATRaNb96qxFke64pY4Hu9Napo0=";
              "styles.css" = "sha256-nB1yGb1L5JeWkcVs0UYnK9jrmu8PPccPSoapGNz9dFg=";
            };
          };
        };
    })
  ];
}
