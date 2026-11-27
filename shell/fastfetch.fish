function fastfetch --wraps=fastfetch
    set -l pm "$HOME/.local/share/omarchy-fetch-logos/bin/pixelmark"
    if isatty stdout; and test -x "$pm"
        if test (count $argv) -eq 1
            switch $argv[1]
                case toggle
                    "$pm" toggle
                    "$pm" decrypt
                    return
                case hand ghost skull noir operator giant mecha city mark omarchy
                    "$pm" use $argv[1]
                    "$pm" decrypt
                    return
            end
        else if test (count $argv) -eq 0
            "$pm" decrypt
            return
        end
    end
    command fastfetch $argv
end
