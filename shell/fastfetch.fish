function fastfetch --wraps=fastfetch
    set -l pm "$HOME/.local/share/fetch-logos/bin/pixelmark"
    if isatty stdout; and test -x "$pm"
        if test (count $argv) -eq 1
            switch $argv[1]
                case -list --list list
                    "$pm" pick
                    return $status
                case toggle
                    "$pm" toggle; or return $status
                    "$pm" decrypt
                    return $status
                case hand ghost skull noir operator giant mecha city reaper grim scythe samurai ronin kabuto wolf hound dire dragon gargoyle beast crt monitor tv ufo alien saucer marine spacemarine astartes sentinel doom mask cyberpunk cyborg neuromancer agent eye circuit pyramid watcher occult ritual hands oracle mark omarchy default stock vanilla off
                    "$pm" use $argv[1]; or return $status
                    "$pm" decrypt
                    return $status
            end
        else if test (count $argv) -eq 0
            "$pm" decrypt
            return $status
        end
    end
    command fastfetch $argv
end
