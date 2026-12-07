# ES-DE game list (via xq): Skyscraper lists a directory interpreted as a file (X/ holding X) as
# ./X/X plus every file inside it; ES-DE wants a single <game> at ./X (a <folder> there is skipped
# as a "Game/folder mismatch")
def arr: if . == null then [] elif type == "array" then . else [.] end;
(.gameList.game | arr) as $games
| (.gameList.folder | arr) as $folders
| [$games[] | (.path | split("/")) as $p | select(($p | length) == 3 and $p[1] == $p[2])] as $dirgames
| ($dirgames | map(.path | split("/")[1])) as $dirs
# path relative to the system folder, e.g. "X" or "X/X"
| def rel: .path | ltrimstr("./");
  def in_dir_game: rel as $r | $dirs | any(. as $d | $r == $d or ($r | startswith("\($d)/")));
  {
    gameList: {
      game: (
        [$games[] | select(in_dir_game | not)]
        # ES-DE's own values (play count, play time, favourite) win over the scraped ones
        + [$dirgames[] | (.path | split("/")[1]) as $d
            | (. + {path: "./\($d)"}) + ([($games + $folders)[] | select(rel == $d)] | add // {})]
      ),
      folder: [$folders[] | select(in_dir_game | not)]
    }
  }
